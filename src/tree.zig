const std = @import("std");
const SlottedPage = @import("slotted_page.zig").SlottedPage;

// idea: copy the hashmap syntax for auto/unmanaged where unmanaged lets you pass in
// a Store impl ? check out hashmap impl for syntax reference

pub fn BeeTree(comptime fanout: usize, comptime k: type, comptime v: type) type {
    return struct {
        page: *Page,
        gpa: std.mem.Allocator,

        const Self = @This();
        pub const Page = SlottedPage(k, v, fanout);

        pub fn init(target: *Self, gpa: std.mem.Allocator) !void {
            const page = try Page.create(gpa, .leaf);
            target.* = .{ .page = page, .gpa = gpa };
        }

        pub fn insert(self: *Self, key: k, value: v) !void {
            self.page = try self.page.insert(self.gpa, key, value);
        }

        pub fn get(self: *const Self, key: k) ?v {
            return self.page.get(key);
        }
    };
}

test "bleh" {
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
    // const left = tree.root.cells[0];
    // const right = tree.root.cells[1];

    // try std.testing.expectEqual(left.key, 0);
    // try std.testing.expectEqual(right.key, 1);

    return error.SkipZigTest;
}
