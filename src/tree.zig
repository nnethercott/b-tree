const std = @import("std");
const Store = @import("Store.zig");
const SlottedPage = @import("slotted_page.zig").SlottedPage;

// idea: copy the hashmap syntax for auto/unmanaged where unmanaged lets you pass in 
// a Store impl ? check out hashmap impl for syntax reference

pub fn BeeTree(comptime fanout: usize, comptime k: type, comptime v: type) type {
    return struct {
        page: *Page,
        store: *Store,

        const Self = @This();
        pub const Page = SlottedPage(k, v, fanout);

        pub fn init(target: *Self, store: *Store) !void {
            const page = try Page.create(store, .leaf);
            target.* = .{ .page = page, .store = store };
        }

        pub fn insert(self: *Self, gpa: std.mem.Allocator, key: k, value: v) !void {
            self.page = try self.page.insert(gpa, self.store, key, value);
        }

        pub fn get(self: *const Self, key: k) ?v {
            return self.page.get(self.store, key);
        }
    };
}

test "bleh" {
    var allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer allocator.deinit();
    const gpa = allocator.allocator();

    const Tree = BeeTree(2, i32, i32);

    var hs: Store.HashStore(Tree.Page) = undefined;
    hs.init(gpa);
    defer hs.deinit();
    var store = hs.store();

    var tree: Tree = undefined;
    try tree.init(&store);
    try tree.insert(gpa, 0, 0);
    try tree.insert(gpa, 1, 1);
    try tree.insert(gpa, 2, 2);

    // OK a split should have occured
    // const left = tree.root.cells[0];
    // const right = tree.root.cells[1];

    // try std.testing.expectEqual(left.key, 0);
    // try std.testing.expectEqual(right.key, 1);

    return error.SkipZigTest;
}
