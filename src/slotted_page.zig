const std = @import("std");
const expect = std.testing.expect;
const Store = @import("Store.zig");

pub fn SlottedPage(comptime capacity: usize, comptime k: type, comptime v: type) type {
    // FIXME: add signature like .init(gpa, &cmpKey) ?

    return struct {
        header: Header,
        offsets: [capacity]usize = undefined,
        cells: [capacity]Cell = undefined,
        len: usize = 0,

        const Self = @This();

        const MAGIC_OFFSET: comptime_int = capacity + 1;

        /// Provisions the raw bytes and id for a new SlottedPage
        pub fn create(store: *Store, kind: Header.CellKind) !*Self {
            const entry = try store.alloc();
            const page_id = entry.key;
            const target: *Self = @ptrCast(@alignCast(entry.bytes));

            target.* = .{ .header = .{
                .kind = kind,
                .id = page_id,
            } };

            return target;
        }

        fn first_cell(self: *const Self) ?Cell {
            if (self.len == 0) {
                return null;
            }
            return self.cells[self.offsets[0]];
        }

        fn last_cell(self: *const Self) ?Cell {
            if (self.len == 0) {
                return null;
            }
            return self.cells[self.offsets[self.len - 1]];
        }

        fn right_page(self: *const Self) ?usize {
            return self.header.right_page;
        }

        fn full(self: *const Self) bool {
            switch (self.header.kind) {
                .leaf => return self.len == capacity,
                .internal => return (self.len == capacity and self.header.right_page != null),
            }
        }

        fn offsets_slice(self: *const Self) []const usize {
            return self.offsets[0..self.len];
        }

        fn cells_slice(self: *const Self) []const Cell {
            return self.cells[0..];
        }

        fn id(self: *const Self) usize {
            return self.header.id;
        }

        /// Appends a cell unordered. Caller must ensure sorting of `offsets` afterwards
        fn push_cell(self: *Self, cell: Cell) void {
            const idx = self.next_free_cell_idx() orelse self.len;
            self.offsets[self.len] = idx;
            self.cells[idx] = cell;
            self.len += 1;
        }

        fn put_siblings(self: *Self, idx: usize, left: *Self, right: *Self) void {
            const cell_idx = self.next_free_cell_idx() orelse self.len;
            // NOTE: when you have a cell with just one header ptr this fails !
            // case capacity = 1
            const cell: Cell = .{
                .key = right.first_cell().?.key,
                .next_page = left.id(),
            };

            if (idx == MAGIC_OFFSET) {
                self.header.right_page = right.id();

                self.offsets[self.len] = cell_idx;
                self.cells[cell_idx] = cell;
                self.len += 1;

                return;
            }

            // shift offsets to the right by 1 at idx to make room for new cell
            @memcpy(self.offsets[idx + 1 .. self.len + 1], self.offsets[idx..self.len]);

            self.offsets[idx] = cell_idx;
            self.cells[cell_idx] = cell;
            // this cell already has the correct key, just change the page it points to
            self.cells[self.offsets[idx + 1]].next_page = right.id();

            self.len += 1;
        }

        /// Indicates the given idx in cells is free. No-op if idx > `fanout`
        fn available(self: *Self, idx: usize) void {
            const one: u32 = @intCast(1);
            self.header.freeblocks |= (one << @as(u5, @intCast(idx)));
            self.header.freeblocks &= Header.FREEBLOCK_MASK;
        }

        /// Retrieves the next available index in the page.
        fn next_free_cell_idx(self: *Self) ?usize {
            return self.header.next_free_idx_mut();
        }

        const Header = struct {
            const CellKind = enum {
                internal,
                leaf,
            };

            id: usize,
            kind: CellKind,

            // each cell stores a pointer to the page where keys are lte than it.
            // here we take the sqlite approach and keep the next ptr in the header
            right_page: ?usize = null,

            /// keeps track of available indexes in the page.cells array
            /// could make this a `comptime_int`
            freeblocks: u32 = 0,

            /// should be like [0,0,..1,1,..1] where @popCount(num) == fanout
            const FREEBLOCK_MASK: u32 = (1 << capacity) - 1;

            fn leaf(i: usize) Header {
                return .{ .kind = .leaf, .id = i };
            }

            fn internal(i: usize) Header {
                return .{ .kind = .internal, .id = i };
            }

            fn next_free_idx_mut(self: *Header) ?usize {
                const ptr = &self.freeblocks;
                const mask = ptr.* & Header.FREEBLOCK_MASK;

                if (mask != 0) {
                    const i = @ctz(mask);
                    const one: u32 = @intCast(1);
                    // unset bit
                    ptr.* = mask & ~(one << @as(u5, @intCast(i)));
                    return i;
                }

                return null;
            }
        };

        const Cell = struct {
            key: k,
            // key_size: usize = @sizeOf(k),

            /// case: `CellKind.Leaf`
            value: ?v = null,

            /// case: `CellKind.Internal`
            /// each separator key has a child pointer, while the last pointer is
            /// stored separately, since it’s not paired with any key
            next_page: ?usize = null,
        };

        // https://ziggit.dev/t/replacement-for-foo-100-since-0-17-0/18713/6
        fn cmp_array(lhs: k, rhs: k) std.math.Order {
            const Elem = @typeInfo(k).array.child;
            return std.mem.order(Elem, &lhs, &rhs);
        }

        // TODO: type inference here to figure out how the ordering should look like
        fn cmp_key(lhs: k, rhs: k) std.math.Order {
            return switch (@typeInfo(k)) {
                .array => cmp_array(lhs, rhs),
                .pointer => |ptr| switch (@typeInfo(ptr.child)) {
                    .array => cmp_array(lhs.*, rhs.*),
                    // https://ziggit.dev/t/switching-on-an-errorset/8976
                    else => std.math.order(lhs[0], rhs[0]),
                },
                else => std.math.order(lhs, rhs),
            };
        }

        fn less_than(lhs: k, rhs: k) bool {
            return switch (cmp_key(lhs, rhs)) {
                .lt => true,
                else => false,
            };
        }

        // HACK: this is needed for heap sorting stuff i guess
        // TODO: see if we can get rid of it
        const CmpHelpers = struct {
            const Ctx = struct { key: k, cells: []const Cell };

            fn lt(ctx: Ctx, lhs: usize, rhs: usize) bool {
                return less_than(ctx.cells[lhs].key, ctx.cells[rhs].key);
            }

            // https://ziggit.dev/t/replacement-for-foo-100-since-0-17-0/18713/6
            fn cmp(ctx: Ctx, offset: usize) std.math.Order {
                return cmp_key(ctx.key, ctx.cells[offset].key);
            }
        };

        const Traversal = struct {
            /// indicates whether we need crumbs or not
            mode: Mode,

            gpa: ?std.mem.Allocator = null,

            /// stores {ptr, split_idx} as a stack
            breadcrumbs: std.ArrayList(struct { *Self, usize }) = .empty,

            /// Traversal helper for binary search
            const Mode = enum {
                insert,
                search,
            };

            fn clear_and_free(self: *Traversal) void {
                self.breadcrumbs.clearAndFree(self.gpa.?);
            }

            fn empty(self: *Traversal) bool {
                return self.breadcrumbs.items.len == 0;
            }

            /// For a given depth retrieves the corresponding cell satisfying the needle query
            /// or returns none
            fn binary_search_cell(self: *Traversal, page: *Self, needle: k) ?Cell {
                _ = self;

                const offsets = page.offsets_slice();
                const cells = page.cells_slice();

                const idx = std.sort.binarySearch(
                    usize,
                    offsets,
                    CmpHelpers.Ctx{ .key = needle, .cells = cells },
                    CmpHelpers.cmp,
                ) orelse return null;

                return cells[offsets[idx]];
            }

            /// Finds the next page at depth N+1 to search for a given needle
            fn binary_search_page(self: *Traversal, page: *Self, needle: k) !usize {
                const offsets = page.offsets_slice();
                const cells = page.cells_slice();

                const offset_idx = std.sort.upperBound(
                    usize,
                    offsets,
                    CmpHelpers.Ctx{ .key = needle, .cells = cells },
                    CmpHelpers.cmp,
                );

                const page_id, const idx = blk: {
                    if (offset_idx < page.len) {
                        const cell_idx = offsets[offset_idx];
                        break :blk .{ cells[cell_idx].next_page.?, offset_idx };
                    }
                    // otherwise item is on the right
                    break :blk .{ page.right_page().?, MAGIC_OFFSET };
                };

                if (self.mode == .insert) {
                    self.breadcrumbs.append(self.gpa.?, .{ page, idx }) catch return error.FailedToAllocate;
                }

                return page_id;
            }
        };

        fn search(self: *Self, store: *Store, t: *Traversal, key: k) !*Self {
            const kind = self.header.kind;

            switch (kind) {
                .internal => {
                    const page_id = try t.binary_search_page(self, key);
                    // zero copy deser from bytes -> self
                    const ptr = store.fetch(page_id).?;
                    const page: *Self = @ptrCast(@alignCast(ptr));
                    return page.search(store, t, key);
                },
                .leaf => return self,
            }
        }

        // FIXME: should get rid of gpa here, it's only needed in the Traversal
        // the height of the tree can be computed by info in (store, fanout)
        pub fn put(self: *Self, gpa: std.mem.Allocator, store: *Store, key: k, value: v) !*Self {
            var root = self;

            var t: Traversal = .{ .mode = .insert, .gpa = gpa };
            defer t.clear_and_free();

            var leaf = try self.search(store, &t, key);

            if (leaf.full()) {
                const items = try leaf.split_recursive_upwards(store, &t);
                const right = items.new_page;

                if (less_than(key, right.first_cell().?.key)) {
                    leaf = self;
                } else {
                    leaf = right;
                }

                // if we visited each breadcrumb we may have created a new root
                if (t.empty()) {
                    root = items.root;
                }
            }

            leaf.push_cell(.{ .key = key, .value = value });

            std.sort.heap(
                usize,
                leaf.offsets[0..leaf.len],
                CmpHelpers.Ctx{ .key = key, .cells = leaf.cells_slice() },
                CmpHelpers.lt,
            );

            return root;
        }

        fn split(self: *Self, store: *Store) !struct { *Self, *Self } {
            if (!self.full()) return error.NoNeedToSplit;

            const kind = self.header.kind;

            const right = try create(store, kind);

            // hacky @divCeil in zig 0.16
            const half: comptime_int = @divFloor(capacity, 2) + (capacity % 2);

            for (self.offsets[half..], 0..) |o, i| {
                right.cells[i] = self.cells[o];
                right.offsets[i] = i;
                self.available(o);
            }

            self.len = half;
            right.len = capacity - half;

            if (kind == .internal) {
                right.header.right_page = self.header.right_page;

                const last = self.last_cell().?;
                self.header.right_page = last.next_page;
                self.available(self.len - 1);
                self.len -= 1;
            }

            return .{ self, right };
        }

        // FIXME: write tests for this when parents.full()
        fn split_recursive_upwards(self: *Self, store: *Store, t: *Traversal) !struct { root: *Self, new_page: *Self } {
            var root = self;

            const left, const right = try self.split(store);
            const crumb = t.breadcrumbs.pop();

            if (crumb == null) {
                // create a new SlottedPage with left, right as siblings
                root = try create(store, .internal);

                root.header.right_page = right.id();
                root.offsets[0] = 0;
                root.cells[0] = .{
                    .key = right.first_cell().?.key,
                    .next_page = left.id(),
                };
                root.len = 1;

                return .{ .root = root, .new_page = right };
            }

            // otherwise use existing parent
            var parent, const idx = crumb.?;

            if (!parent.full()) {
                parent.put_siblings(idx, left, right);
                root = parent;
            } else {
                const items = try parent.split_recursive_upwards(store, t);

                if (idx != MAGIC_OFFSET) {
                    parent.put_siblings(idx, left, right);
                } else {
                    items.new_page.put_siblings(idx - parent.len, left, right);
                }
                root = items.root;
            }

            return .{ .root = root, .new_page = right };
        }

        /// Combine two slotted pages. Generally, elements from the right sibling are moved to the left one,
        /// During the merge of nonleaf nodes, we have to pull the corresponding separator key from the parent
        /// (i.e., demote it)
        // TODO: signal dropping of this next page to the store ?
        fn merge(self: *Self, other: *Self, store: *Store) !void {
            // demote my header pointer
            const kind = self.header.kind;

            if (kind == .internal) {
                const header_page = self.right_page().?;

                const sep = blk: {
                    const buf = store.fetch(header_page).?;
                    const page: *Self = @ptrCast(@alignCast(buf));
                    break :blk page.first_cell().?.key;
                };

                const cell: Cell = .{ .key = sep, .next_page = header_page };
                self.push_cell(cell);
            }

            for (other.offsets[0..other.len()]) |idx| {
                const cell = other.cells_slice()[idx];
                self.push_cell(cell);
            }

            if (kind == .internal) {
                self.header.right_page = other.right_page();
            }
        }

        fn merge_recursive_upwards() !void {
            // TODO: use the breadcrumbs from deletion to know which idx we need to overwrite
            // the stitch point at and flag to store that some id's are now free again
        }

        pub fn get(self: *const Self, store: *Store, key: k) ?v {
            var t: Traversal = .{ .mode = .search };

            // SAFETY: no allocations are done in search mode
            const self_mut: *Self = @constCast(self);
            const leaf = self_mut.search(store, &t, key) catch unreachable;
            const cell = t.binary_search_cell(leaf, key);
            return cell.?.value.?;
        }
    };
}

test "ordering" {
    const Page = SlottedPage(3, i32, i32);

    const offsets: [3]usize = .{ 1, 2, 0 };
    const cells: [3]Page.Cell = .{
        .{ .key = 3, .value = 3 },
        .{ .key = 0, .value = 0 },
        .{ .key = 1, .value = 1 },
    };

    // search in the middle
    var idx = std.sort.upperBound(
        usize,
        offsets[0..],
        Page.CmpHelpers.Ctx{ .key = 2, .cells = cells[0..] },
        Page.CmpHelpers.cmp,
    );
    try std.testing.expectEqual(idx, 2);

    // search past the right
    idx = std.sort.upperBound(
        usize,
        offsets[0..],
        Page.CmpHelpers.Ctx{ .key = 4, .cells = cells[0..] },
        Page.CmpHelpers.cmp,
    );
    try std.testing.expectEqual(idx, 3);
}

test "splits on leaf node" {
    var allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer allocator.deinit();
    const gpa = allocator.allocator();

    const Page = SlottedPage(3, i32, i32);

    // testing store
    var hs: Store.hash_store(Page) = undefined;
    hs.init(gpa);
    defer hs.deinit();
    var store = hs.store();

    var root: *Page = try .create(&store, .leaf);
    root.offsets = .{ 1, 0, 2 };
    root.cells = .{
        .{ .key = 1, .value = 1 },
        .{ .key = 0, .value = 0 },
        .{ .key = 2, .value = 2 },
    };
    root.len = 3;

    try std.testing.expect(root.full());

    const left, const right = try root.split(&store);

    try std.testing.expectEqualSlices(usize, left.offsets_slice(), &.{ 1, 0 });
    try std.testing.expectEqual(left.header.freeblocks, 4);
    try std.testing.expectEqual(left.cells_slice()[1], Page.Cell{ .key = 0, .value = 0 });
    try std.testing.expectEqual(left.cells_slice()[0], Page.Cell{ .key = 1, .value = 1 });

    try std.testing.expectEqualSlices(usize, right.offsets_slice(), &.{0});
    try std.testing.expectEqual(right.header.freeblocks, 0);
    try std.testing.expectEqual(right.cells_slice()[0], Page.Cell{ .key = 2, .value = 2 });
}

test "splits on internal node" {
    var allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer allocator.deinit();
    const gpa = allocator.allocator();

    const Page = SlottedPage(3, i32, i32);

    var hs: Store.hash_store(Page) = undefined;
    hs.init(gpa);
    defer hs.deinit();
    var store = hs.store();

    // page that we'll use as the right ptr
    var right_page: *Page = try .create(&store, .leaf);
    _ = try right_page.put(gpa, &store, 3, 3);

    var internal: *Page = try .create(&store, .internal);
    internal.header.right_page = right_page.id();
    internal.cells = .{
        Page.Cell{ .key = 0 },
        Page.Cell{ .key = 1 },
        Page.Cell{ .key = 2 },
    };
    internal.offsets = .{ 0, 1, 2 };
    internal.len = 3;

    try std.testing.expect(internal.full());

    const left, const right = try internal.split(&store);

    try std.testing.expectEqualSlices(usize, left.offsets_slice(), &.{0});
    try std.testing.expectEqual(left.header.freeblocks, 6);
    try std.testing.expectEqual(left.cells_slice()[0], Page.Cell{ .key = 0 });
    // NOTE: should check that Page.Cell{.key = 1 } in left.header.right_page ...

    try std.testing.expectEqual(right.header.freeblocks, 0);
    try std.testing.expectEqual(right.cells_slice()[0], Page.Cell{ .key = 2 });
    try std.testing.expectEqual(right.header.right_page, right_page.id());
}

test "put siblings" {
    var allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer allocator.deinit();
    const gpa = allocator.allocator();

    const Page = SlottedPage(2, i32, i32);

    var hs: Store.hash_store(Page) = undefined;
    hs.init(gpa);
    defer hs.deinit();
    var store = hs.store();

    // setup
    var left: *Page = try .create(&store, .leaf);
    _ = try left.put(gpa, &store, 0, 0);
    _ = try left.put(gpa, &store, 1, 1);

    var right: *Page = try .create(&store, .leaf);
    _ = try right.put(gpa, &store, 2, 2);
    _ = try right.put(gpa, &store, 3, 3);

    var root: *Page = try .create(&store, .internal);
    root.header.right_page = right.id();
    root.cells[0] = .{ .key = 2, .next_page = left.id() };
    root.offsets[0] = 0;
    root.len = 1;

    // insert without touching right branch
    const left_left, const left_right = try left.split(&store);
    try std.testing.expectEqual(root.first_cell().?.key, 2);
    root.put_siblings(0, left_left, left_right);
    try std.testing.expectEqual(root.first_cell().?.key, 1);
    try std.testing.expectEqual(root.last_cell().?.key, 2);

    // pretend like we didn't do the above
    root.len -= 1;

    // okay now split the item on the right
    const right_left, const right_right = try right.split(&store);
    root.put_siblings(Page.MAGIC_OFFSET, right_left, right_right);
    try std.testing.expectEqual(root.last_cell().?.key, 3);
    try std.testing.expectEqual(root.last_cell().?.next_page, right_left.id());
    try std.testing.expectEqual(root.header.right_page, right_right.id());
}

// FIXME: write a test for splitCascade
test "split cascade" {}

// i. offset_idx == fanout (leaf was in right page of parent)
// WARN: I'm unsure this case is handled properly:
// ii. => we're in right sibling
test "split cascade with insert on far right" {}
