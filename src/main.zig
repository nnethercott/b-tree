const std = @import("std");
const expect = std.testing.expect;

const btree = @import("tree.zig");
const page = @import("slotted_page.zig");
const manager = @import("page_manager.zig");
const hash_store = @import("Store.zig").hash_store;

const BTree = btree.BTree;

pub fn main(init: std.process.Init) !void {
    // try foo(init);
    try bleh(init);
}

// TODO: how to do tmp dir + page managed store ?
fn bleh(init: std.process.Init) !void {
    // var tree: BTree(i32, [:0]const u8) = undefined;
    // tree.init(gpa);
    // fanout should be determined automatically
    const Tree = BTree(2, [:0]const u8, [:0]const u8);

    var arena = init.arena;
    const gpa = arena.allocator();

    // this needs to be hidden !
    var hs: hash_store(Tree.Page) = undefined;
    hs.init(gpa);
    defer hs.deinit();
    var store = hs.store();
    var tree: Tree = undefined;
    try tree.init(&store);

    try tree.insert(gpa, "hello", "world");
    std.debug.print("{s}\n", .{tree.get("hello").?});
}
