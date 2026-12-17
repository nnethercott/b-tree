const std = @import("std");
const expect = std.testing.expect;

const BeeTree = @import("tree.zig").BeeTree;
const page = @import("slotted_page.zig");
const manager = @import("page_manager.zig");
const HashStore = @import("Store.zig").HashStore;

pub fn main(init: std.process.Init) !void {
    var arena = init.arena;
    const gpa = arena.allocator();

    const Tree = BeeTree(2, [:0]const u8, [:0]const u8);
    var tree: Tree = undefined;
    try tree.init(gpa);

    try tree.insert("hello", "world");
    std.debug.print("{s}\n", .{tree.get("hello").?});
}
