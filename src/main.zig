const std = @import("std");
const expect = std.testing.expect;

const btree = @import("tree.zig");
const page = @import("slotted_page.zig");
// const manager = @import("page_manager.zig");
const hash_store = @import("Store.zig").hash_store;

const BTree = btree.BTree;

pub fn main(init: std.process.Init) !void {
    // try foo(init);
    try bleh(init);
}

// fn foo(init: std.process.Init) !void {
//     var m: manager.PageManager = undefined;
//     try m.init("nate.db", init.io, std.heap.pageSize());
//
//     var store = m.store();
//
//     const kv = try store.alloc();
//     const buf = kv.bytes;
//
//     var fba: std.heap.FixedBufferAllocator = .init(buf);
//     _ = try std.fmt.allocPrint(fba.allocator(), "hello, from nate", .{});
//     try m.map.write(init.io);
//
//     _ = try store.alloc();
//     // _ = try store.alloc();
// }

fn bleh(init: std.process.Init) !void {
    var arena = std.heap.ArenaAllocator.init(init.gpa);
    defer arena.deinit();
    const gpa = arena.allocator();

    const Tree = BTree(2, i32, i32);
    var hs: hash_store(Tree.Page) = undefined;

    hs.init(gpa);
    defer hs.deinit();
    var store = hs.store();

    // okok
    var tree: Tree = undefined;
    try tree.init(&store);

    try tree.insert(gpa, 0, 0);
    try tree.insert(gpa, 1, 1);
    try tree.insert(gpa, 2, 2);
    try tree.insert(gpa, 3, 3);
    try tree.insert(gpa, 4, 4);

    var iter = hs.table.iterator();

    while (iter.next()) |item| {
        std.debug.print("key: {any}\n", .{item.key_ptr.*});
    }
}
