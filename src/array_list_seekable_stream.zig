const std = @import("std");
const Allocator = std.mem.Allocator;

list: *std.ArrayList(u8),
cursor: u64 = 0,

const Self = @This();

pub fn init(list: *std.ArrayList(u8)) Self {
    return .{ .list = list };
}

pub const NoError = error{};
pub const Writer = std.io.Writer(*Self, Allocator.Error, write);

pub fn writer(self: *Self) Writer {
    return .{ .context = self };
}

pub const SeekableStream = std.io.SeekableStream(
    *Self,
    NoError,
    NoError,
    seekTo,
    seekBy,
    getPos,
    getEndPos,
);

pub fn seekableStream(self: *Self) SeekableStream {
    return .{ .context = self };
}

pub fn seekTo(self: *Self, offset: u64) NoError!void {
    self.cursor = offset;
}

pub fn seekBy(self: *Self, offset: i64) NoError!void {
    if (offset >= 0) self.cursor += @intCast(offset) else self.cursor -= @intCast(@abs(offset));
}

pub fn getPos(self: *Self) NoError!u64 {
    return self.cursor;
}

pub fn getEndPos(self: *Self) NoError!u64 {
    return self.list.items.len;
}

pub fn seekFromEnd(self: *Self, offset: i64) NoError!void {
    self.cursor = try self.getEndPos();
    try self.seekBy(offset);
}

pub fn write(self: *Self, bytes: []const u8) Allocator.Error!usize {
    while (self.cursor > self.list.items.len) try self.list.append(0);
    for (bytes) |b| {
        if (self.cursor == self.list.items.len) {
            try self.list.append(b);
        } else {
            self.list.items[self.cursor] = b;
        }
        self.cursor += 1;
    }
    return bytes.len;
}
