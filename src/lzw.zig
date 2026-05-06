const std = @import("std");
const io = std.io;
const Allocator = std.mem.Allocator;

pub const decompress = @cImport(@cInclude("lzw_decomp.h"));

pub fn compress(ally: Allocator, in: []const u8, out: anytype) !void {
    var inrdr = std.io.fixedBufferStream(in);
    const frequency_table = try FrequencyTable.init(ally, inrdr.reader().any());
    defer frequency_table.deinit();

    const root_trie = try writeTableAndFilterPatterns(ally, frequency_table, out);
    defer root_trie.deinit(ally);

    var i: usize = 0;
    while (i < in.len) {
        var j: usize = 0;
        var trie = &root_trie;
        var found: ?struct { usize, u16 } = null;

        while (i + j < in.len) : (j += 1) {
            if (trie.end) |end| found = .{ j, end };
            const val = in[i + j];
            trie = trie.children[val] orelse break;
        }

        if (found) |f| {
            const off, const code = f;
            try out.writer().writeInt(u16, code + 256, .big);
            i += off;
        } else {
            try out.writer().writeInt(u16, @intCast(in[i]), .big);
            i += 1;
        }
    }
}

const Trie = struct {
    end: ?u16,
    children: [256]?*Trie,

    pub const empty = std.mem.zeroes(Trie);

    pub fn put(self: *Trie, ally: Allocator, key: []const u8, value: u16) !void {
        var trie = self;
        for (key) |k| {
            trie = try trie.getOrAlloc(ally, k);
        }
        trie.end = value;
    }

    fn getOrAlloc(self: *Trie, ally: Allocator, key: u8) !*Trie {
        if (self.children[key]) |trie| {
            return trie;
        } else {
            self.children[key] = try ally.create(Trie);
            self.children[key].?.* = std.mem.zeroes(Trie);
            return self.children[key].?;
        }
    }

    pub fn deinit(self: Trie, ally: Allocator) void {
        for (self.children) |child| {
            if (child) |ch| {
                ch.deinit(ally);
                ally.destroy(ch);
            }
        }
    }
};

/// Filter out patterns that cost more to store than they save.
/// Writes the pattern table to the given file and returns a Trie of the patterns.
fn writeTableAndFilterPatterns(ally: Allocator, frequency_table: FrequencyTable, f: anytype) !Trie {
    var patterns: Trie = .empty;

    const PatternTableEntry = struct { pat: []const u8, off: u16 };
    var patterns_list: std.ArrayList(PatternTableEntry) = .init(ally);
    defer patterns_list.deinit();

    for (256..frequency_table.patterns.size) |i| {
        const elem = frequency_table.frequencies.items[i];
        const bytes_saved = elem.@"0".len * elem.@"1";
        // takes more bytes to store the pattern than it saves
        if (bytes_saved <= elem.@"0".len + 3) continue;
        // pattern is too big to store.
        if (elem.@"0".len > 255) continue;
        // too many patterns cannot store.
        if (patterns_list.items.len >= 32767 - 1) break;

        try patterns.put(ally, elem.@"0", @intCast(patterns_list.items.len));

        const off = if (patterns_list.getLastOrNull()) |last| last.off + last.pat.len else 0;
        try patterns_list.append(.{
            .pat = elem.@"0",
            .off = @intCast(off),
        });
    }

    try f.writer().writeInt(u16, @intCast(patterns_list.items.len), .big);

    for (patterns_list.items) |value| {
        try f.writer().writeInt(u8, @intCast(value.pat.len), .big);
        try f.writer().writeInt(u16, @intCast(value.off), .big);
    }

    for (patterns_list.items) |value| {
        try f.writer().writeAll(value.pat);
    }

    return patterns;
}

/// Frequency table containing patterns and their frequencies.
/// Uses Lempel-Ziv-Welch to find patterns in the data.
const FrequencyTable = struct {
    /// Map of pattern codes to (pattern, frequency) pairs.
    frequencies: std.ArrayListUnmanaged(struct { []const u8, u32 }),
    /// Map of patterns to pattern codes.
    /// The numbers 0...255 have the same code as their value, e.g value `&[_]u8{50}` has pattern code `50`.
    patterns: std.StringHashMapUnmanaged(usize),

    allocator: Allocator,

    /// Construct a frequency table of patterns using LZW.
    /// error.EndOfStream if there aren't enough bytes to construct a frequency table.
    pub fn init(ally: Allocator, rdr: io.AnyReader) !FrequencyTable {
        var table: FrequencyTable = .{
            .frequencies = try .initCapacity(ally, 256),
            .patterns = .empty,
            .allocator = ally,
        };

        for (0..256) |i| {
            try table.put(&[1]u8{@intCast(i)});
        }

        var p = try std.ArrayList(u8).initCapacity(ally, 128);
        defer p.deinit();

        try p.append(try rdr.readByte());

        while (try readByteOrEof(rdr)) |ch| {
            try p.append(ch);

            if (!table.patterns.contains(p.items)) {
                // insert p+ch
                try table.put(p.items);
                // increment freq of p
                table.incrementFreq(p.items[0 .. p.items.len - 1]);
                // set p = ch
                p.items[0] = p.items[p.items.len - 1];
                p.items.len = 1;
            }
        }

        return table;
    }

    /// Increase the frequency of a key in the frequency table.
    fn incrementFreq(self: *FrequencyTable, key: []const u8) void {
        const code = self.patterns.get(key) orelse @panic("Key not in map");
        self.frequencies.items[code].@"1" += 1;
    }

    /// Puts a key into the frequency table.
    /// This function allocates memory for the key.
    fn put(self: *FrequencyTable, key: []const u8) !void {
        const arr = try self.allocator.alloc(u8, key.len);
        std.mem.copyForwards(u8, arr, key);

        try self.patterns.put(self.allocator, arr, self.frequencies.items.len);
        try self.frequencies.append(self.allocator, .{ arr, 0 });
    }

    pub fn deinit(self: FrequencyTable) void {
        var table: FrequencyTable = self;
        var iter = table.patterns.keyIterator();
        while (iter.next()) |k| {
            table.allocator.free(k.*);
        }
        table.patterns.deinit(table.allocator);
        table.frequencies.deinit(table.allocator);
    }
};

fn readByteOrEof(rdr: io.AnyReader) !?u8 {
    var result: [1]u8 = undefined;
    const amt_read = try rdr.read(result[0..]);
    if (amt_read < 1) return null;
    return result[0];
}
