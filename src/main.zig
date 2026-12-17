const std = @import("std");
const expect = std.testing.expect;

const BeeTree = @import("tree.zig").BeeTree;
const page = @import("slotted_page.zig");
const manager = @import("page_manager.zig");
const HashStore = @import("Store.zig").HashStore;

pub fn main(init: std.process.Init) !void {
    _ = init;

    var buf: [2048]u8 = undefined;
    @memset(&buf, 0);
    var fba: std.heap.FixedBufferAllocator = .init(&buf);
    var arena: std.heap.ArenaAllocator = .init(fba.allocator());

    const Tree = BeeTree(3, [:0]const u8, [:0]const u8);
    var tree: Tree = undefined;
    try tree.init(arena.allocator());

    // not handling duplicates right now :(
    try tree.insert("hello", "world");
    try tree.insert("a", "a");
    try tree.insert("b", "b");
    try tree.insert("c", "c");

    // std.debug.print("{any}\n", .{tree.root.cells});
    std.debug.print("{s}\n", .{tree.get("hello").?});
    std.debug.print("{s}\n", .{tree.get("a").?});

    std.debug.print("tree height: {d}\n", .{tree.height});
    std.debug.print("fba end index: {d}\n", .{fba.end_index});
}
