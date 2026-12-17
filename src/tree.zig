const std = @import("std");
const SlottedPage = @import("slotted_page.zig").SlottedPage;

// idea: copy the hashmap syntax for auto/unmanaged where unmanaged lets you pass in
// a Store impl ? check out hashmap impl for syntax reference

pub fn BeeTree(comptime fanout: usize, comptime k: type, comptime v: type) type {
    if (fanout < 2) {
        @compileError("fanout must be at least 2");
    }

    return struct {
        root: *Page,
        gpa: std.mem.Allocator,
        height: usize,

        const Self = @This();
        pub const Page = SlottedPage(k, v, fanout);

        pub fn init(target: *Self, gpa: std.mem.Allocator) !void {
            const page = try Page.create(gpa, .leaf);
            target.* = .{ .root = page, .gpa = gpa, .height = 1 };
        }

        pub fn insert(self: *Self, key: k, value: v) !void {
            const root = try self.root.insert(self.gpa, key, value);

            // if a split occured increment height
            if (root != self.root) {
                self.height += 1;
            }

            self.root = root;
        }

        pub fn get(self: *const Self, key: k) ?v {
            return self.root.get(key);
        }
    };
}

test "splits on beetree work as expected" {
    var allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer allocator.deinit();
    const gpa = allocator.allocator();

    const Tree = BeeTree(2, i32, i32);
    var tree: Tree = undefined;
    try tree.init(gpa);

    try tree.insert(0, 0);
    try tree.insert(1, 1);
    try tree.insert(2, 2);

    // OK a split should have occured
    try std.testing.expectEqual(tree.height, 2);

    const root = tree.root;
    try std.testing.expectEqual(root.cells[0].key, 1);
    try std.testing.expectEqual(root.len, 1);

    const left = root.cells[0].next_page.?;
    try std.testing.expectEqual(left.len, 1);

    const right = root.header.right_page.?;
    try std.testing.expectEqual(right.len, 2);

    // return error.SkipZigTest;
}
