const std = @import("std");
const builtin = @import("builtin");

pub const midi = @import("midi.zig");
pub const wav = @import("wav.zig");
pub const lzw = @import("lzw.zig");
pub const synth = @cImport(@cInclude("synth.h"));
pub const ArrayListSeekableStream = @import("array_list_seekable_stream.zig");

const virt_arduino = @cImport(@cInclude("virt_arduino.h"));

fn read(off: ?*anyopaque) callconv(.C) u8 {
    return @as(*u8, @ptrCast(off.?)).*;
}

pub fn calculateFrequencyTable() [128]u16 {
    var table: [128]u16 = undefined;
    for (0..128) |key| {
        const k: f64 = @floatFromInt(key);
        const f = 440 * std.math.pow(f64, 2, (k - 57) / 12);
        const f_int: u16 = @intFromFloat(std.math.round(f));
        table[key] = f_int;
    }
    return table;
}

pub fn calculateSinTable() [256]u8 {
    var table: [256]u8 = undefined;
    for (0..256) |i| {
        const t = @as(f64, @floatFromInt(i)) / 256 * std.math.tau;
        const s = (2.0 / std.math.pi) * std.math.asin(std.math.sin(t));
        const value = (s + 1) / 2 * 255;
        const value_int: u8 = @intFromFloat(std.math.round(value));
        table[i] = value_int;
    }
    return table;
}

test "virt arduino" {
    var tmpdir = std.testing.tmpDir(.{});
    defer tmpdir.cleanup();

    const file = try tmpdir.dir.createFile("virt.wav", .{});
    defer file.close();

    try synthvirt(file);
}

pub fn synthvirt(file: std.fs.File) !void {
    var wavfile = try wav.WavFileWriter.open(file, .{
        .audio_format = .PCM,
        .bits_per_sample = 8,
        .num_channels = 1,
        .sample_rate = virt_arduino.test_get_SAMPLE_RATE(),
    });

    virt_arduino.test_sanity_check();
    virt_arduino.setup();

    while (virt_arduino.test_synth_cont()) {
        virt_arduino.ISR_TIMER1_COMPA_vect();
        const value = (@as(u16, virt_arduino.test_getOCR2A()) + @as(u16, virt_arduino.test_getOCR2B())) / 2;
        try wavfile.writer().writeByte(@as(u8, @intCast(value)));
        try wavfile.flush();
    }
}

const rdtsc = if (builtin.target.cpu.arch == .x86_64) struct {
    fn rdtsc() u64 {
        var low: u64 = 0;
        var high: u64 = 0;
        asm volatile ("rdtsc"
            : [low] "={eax}" (low),
              [high] "={edx}" (high),
        );
        return (high << 32) | low;
    }
}.rdtsc else @compileError("rdtsc not supported on this architecture");

test "synth complex" {
    const ally = std.testing.allocator;

    var genino_data: std.ArrayList(u8) = .init(ally);
    defer genino_data.deinit();

    try genino_data.writer().writeAll(&[_]u8{
        0, 0, 0, 128, 0, 176, 0, 0, 0, 0, 0, 40, 0, 176, 0, 128, 0, 183, 0, 0, 0, 0, 0, 40, 0, 176, 0, 128, 0, 48, 0, 0, 0, 0, 0, 40, 0, 176, 0, 128, 0, 55,
    });

    var frequency_table = calculateFrequencyTable();
    var sin_table = calculateSinTable();
    const p2_sample_rate: u8 = 13;
    const sample_rate: u16 = 1 << p2_sample_rate;

    var syn = synth.synth_create(read, .{
        .len = genino_data.items.len,
        .ptr = genino_data.items.ptr,
    }, p2_sample_rate, &frequency_table, &sin_table);

    var tmpdir = std.testing.tmpDir(.{});
    defer tmpdir.cleanup();

    const file = try std.fs.cwd().createFile("complex.wav", .{});
    var wavfile = try wav.WavFileWriter.open(file, .{
        .audio_format = .PCM,
        .bits_per_sample = 8,
        .num_channels = 1,
        .sample_rate = sample_rate,
    });

    while (synth.synth_cont(&syn)) {
        try wavfile.writer().writeInt(u8, synth.synth_next(&syn), .little);
    }
    try wavfile.flush();
}

test "synth simple" {
    const ally = std.testing.allocator;

    var in: std.ArrayList(u8) = .init(ally);
    defer in.deinit();

    const p2_sample_rate: u8 = 13;
    const sample_rate: u16 = 1 << p2_sample_rate;

    // play C
    try in.writer().writeAll(&[_]u8{ 1 << 7, 1 << 7 | 48 }); // C
    // for 5 seconds
    try in.writer().writeInt(u64, sample_rate * 5, .big);

    var outbuf: std.ArrayList(u8) = .init(ally);
    defer outbuf.deinit();
    var out = ArrayListSeekableStream.init(&outbuf);
    try lzw.compress(ally, in.items, &out);

    var frequency_table = calculateFrequencyTable();
    var sin_table = calculateSinTable();

    var syn = synth.synth_create(read, .{
        .len = outbuf.items.len,
        .ptr = outbuf.items.ptr,
    }, p2_sample_rate, &frequency_table, &sin_table);

    var tmpdir = std.testing.tmpDir(.{});
    defer tmpdir.cleanup();

    const file = try std.fs.cwd().createFile("simple.wav", .{});
    var wavfile = try wav.WavFileWriter.open(file, .{
        .audio_format = .PCM,
        .bits_per_sample = 8,
        .num_channels = 1,
        .sample_rate = sample_rate,
    });

    while (synth.synth_cont(&syn)) {
        try wavfile.writer().writeInt(u8, synth.synth_next(&syn), .little);
    }

    try wavfile.flush();
}

test "compress and decompress" {
    const ally = std.testing.allocator;

    var data: std.ArrayList(u8) = .init(ally);
    defer data.deinit();

    var rng: std.Random.DefaultPrng = .init(123);

    for (0..(rng.next() & 0xfff)) |_| {
        try data.writer().writeInt(u64, rng.next(), .little);
    }

    var compressed_data: std.ArrayList(u8) = .init(ally);
    defer compressed_data.deinit();

    var out: ArrayListSeekableStream = .init(&compressed_data);
    try lzw.compress(ally, data.items, &out);

    var it = lzw.decompress.lzw_iter_create(read, .{
        .len = compressed_data.items.len,
        .ptr = compressed_data.items.ptr,
    });

    var uncompressed_data: std.ArrayList(u8) = .init(ally);
    defer uncompressed_data.deinit();

    while (lzw.decompress.lzw_iter_cont(&it)) {
        try uncompressed_data.append(lzw.decompress.lzw_iter_next(&it));
    }

    try std.testing.expectEqualSlices(u8, data.items, uncompressed_data.items);
}
