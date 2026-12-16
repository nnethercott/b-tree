const std = @import("std");
const Io = std.Io;
const Store = @import("Store.zig");

// TODO:(roaring)
// - move the translate c step to build.zig
// - figure out how to serialize/deserialize the bitmap
// const roaring = @import("roaring.zig");

// FIXME: better error handling/conversions

pub const PageManager = struct {
    io: std.Io,
    map: Io.File.MemoryMap,
    offset: usize = 0,
    page_size: usize,

    // in_use: *roaring.roaring_bitmap_t,

    const Self = @This();

    pub fn init(target: *PageManager, file_name: []const u8, io: Io, len: usize) !void {
        // https://cookbook.ziglang.cc/01-02-mmap-file/
        const file = try std.Io.Dir.cwd().createFile(io, file_name, .{
            .read = true,
            .exclusive = false,
            .truncate = true,
        });
        errdefer file.close(io);
        try file.setLength(io, len);

        // TODO: check if is this mapped private -> implies diff processes CoW iiuc
        const map = try file.createMemoryMap(io, .{ .len = len });
        errdefer map.destroy(io);

        target.* = .{
            .io = io,
            .map = map,
            .page_size = std.heap.pageSize(),
            // .in_use = roaring.roaring_bitmap_create(),
        };
    }

    fn deinit(target: *PageManager) void {
        target.map.destroy(target.io);
    }

    fn get_page(self: *const Self, page_id: usize) []u8 {
        return self.map.memory[page_id * self.page_size .. (page_id + 1) * self.page_size];
    }

    fn alloc(ptr: *anyopaque) Store.StoreError!Store.KV {
        // FIXME: should throw some kind of error if we're  past the map size
        // if (self.offset * self.page_size >= self.map.memory.len) {
        //     // do something !
        // }

        const self: *Self = @ptrCast(@alignCast(ptr));

        const id = self.offset;
        const kv: Store.KV = .{
            .key = id,
            .bytes = self.get_page(id),
        };
        self.offset += 1;

        return kv;
    }

    fn fetch(ptr: *anyopaque, id: usize) ?[]u8 {
        const self: *Self = @ptrCast(@alignCast(ptr));

        if (id >= self.offset) {
            return null;
        }
        return self.get_page(id);
    }

    // Returns a mmap-backed implementation of the `Store` interface
    pub fn store(self: *Self) Store {
        return .{
            .ptr = self,
            .vtable = &.{
                .alloc = Self.alloc,
                .fetch = Self.fetch,
            },
        };
    }
};

test "test mincore asserts single page touched" {}
