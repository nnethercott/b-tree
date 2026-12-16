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


# stuff i have to do slash ideas
- "...even though we are dealing with 8KB pages, the pager itself will issue work with chunks of 2MB in size each time" [raven db](https://ayende.com/blog/195713-b/implementing-a-file-pager-in-zig-overall-design)
    - right now i'm fetching `std.heap.pageSize()` many kb per alloc
- check over the zig `SmpAllocator` definition to see how we tier memory sizes based on requests. we did something like next poweres of 2 in various classes
    - could inform our allocation backend
    - Q(to learn in freetime): how could a program use two different allocators ? 
        - when one of them is an arena it makes sense, otherwise how do they "play nicely" ?
- [raven db](https://ayende.com/blog/195745-c/implementing-a-file-pager-in-zig-managing-chunk-metadata)
     - for the size of the block we're allocating we know the first few bits of the ptr addr can store metadata 
        - example: 2mb = 2^21 => ptr must have 21 leading zeros. we can pack some info in there, then ignore it when reading from the ptr !

- idea: testing impl using MAP_ANONYMOUS instead of the hashmap
    -> this is just using `std.heap.page_allocator` i think

- b-link tree for inspo on latching/crabbing 

## from howard chu slides on lmdb
- "LMDB uses a cursor struct with a fixed-size stack to record position in tree" 
    - is this the same as our `Traversal` struct ? if so "fixed-size" would let us discard allocator passed everywhere
- how does CoW relate to our slotted page ? like if one txn writes a new entry in some leaf does the kernel duplicate this page for us ?
    - if so, how do we know its page id to update parent ptr ?
- slide 105: 
    - "Fixed Mapping
        – Uses a fixed address for the memory map
        – Allows complex pointer-based data structures to be
        stored directly with minimal serialization
        – Objects using persistent addresses can thus be
        read back and used directly, with no deserialization"
    - -> this puts into words nicely what we're doing !

