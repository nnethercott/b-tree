# b-tree
A very very basic B+ Tree implementation in zig.

# usage
```zig
const std = @import("std");

const BTree = @import("tree.zig").BTree;
const PageManager = @import("page_manager.zig").PageManager;

fn main(init: std.process.Init) !void {
    var arena = std.heap.ArenaAllocator.init(init.gpa);
    defer arena.deinit();
    const gpa = arena.allocator();

    // should be hidden in the internals
    var m: PageManager = undefined;
    try m.init("tree.db", init.io, std.heap.pageSize());

    // comptime-known data structure 
    const Tree = BTree(2, i32, i32);
    var db: Tree = undefined;

    var store = m.store();
    try db.init(&store);

    try db.insert(gpa, 0, 0);
    try db.insert(gpa, 1, 1);
    try db.insert(gpa, 2, 2);

    std.debug.print("{d}\n", .{db.get(2)});
}
```

# design

## slotted pages
The db is a `mmap`ed file consisting of "slotted pages". Each slotted page maps 1:1 with a kernel page, and is filled on a best-effort basis. Slotted pages store a header, offsets, and cells (a wrapper around the `comptime`-known type the db holds).

```sh
◄────────────────── kernel page ─────────────────────►

┌┌──────┬┬─┐┌─┐┌─┬────────┌───────┐┌───────┐┌───────┐─┐
││      ││ ││ ││ │        │       ││       ││       │ │
││header││x││x││x│ empty  │ cell  ││ cell  ││ cell  │ │
││      ││││││││││        │       ││       ││       │ │
└└──────┴┴┼┘└┼┘└┼┴────────└───▲───┘└───▲───┘└───▲───┘─┘
          │  │  │             │        │        │
          └──┼──┼─────────────┼────────┘        │
             └──┼─────────────┘                 │
                └───────────────────────────────┘
```

## offsets

Offsets are simply an array of `usize`. Offsets `[o1,o2,...,on]` are ordered such that for a given comparison function we have `cmp(cells[oi], cells[oj]) == .lt` where `i<j`.

```sh
┌─┐┌─┐┌─┐┌─┐┌─┐────┐
│1││4││3││0││2│    │
└─┘└─┘└─┘└─┘└─┘────┘
```

As new elements are inserted in the back of the slotted page (wrapped as `Cell`s, growing upwards), the offsets are re-sorted to preserve this ordering. We _could_ ignore the offsets entirely and shuffle cells around, but this might involve potentially large copies.

## header

The header store additional metadata used to identify a given slotted page. This includes the kernel page id, the type of cell being stored in the page, as well as a [freelist](https://en.wikipedia.org/wiki/Bitmap) which keeps track of free'd cells.

```zig
{
    id: usize,
    kind: CellKind,
    freeblocks: u32 = 0,
    // each cell stores a pointer to the page where keys are lte than it.
    // here we take the sqlite approach and keep the next ptr in the header
    right_page: ?usize = null,
}
```

This should also store other stuff like versioning info etc, but i'm lazy.

## cells
A small struct wrapping the `(k,v)` tuples being stored in the b-tree.

Leaf nodes store the actual values provided by users during a `tree.insert(k,v)`, while internal nodes store pointers to other slotted pages which are traversed at search/insertion time.

```zig
const Cell = struct {
    key: k,
    /// case: `CellKind.Leaf`
    value: ?v = null,
    /// case: `CellKind.Internal`
    next_page: ?usize = null,
};
```
