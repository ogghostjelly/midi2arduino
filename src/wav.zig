const std = @import("std");
const io = std.io;
const File = std.fs.File;

pub const WavFileWriter = struct {
    file: File,
    options: WavOptions,
    bytes_written: u32,

    const Self = @This();

    pub const Writer = io.Writer(*Self, File.WriteError, write);

    pub fn open(file: File, options: WavOptions) !Self {
        try file.seekTo(WAV_HEADER_SIZE); // skip the header section
        return .{ .file = file, .options = options, .bytes_written = 0 };
    }

    pub fn writer(self: *Self) Writer {
        return .{ .context = self };
    }

    pub fn write(self: *Self, bytes: []const u8) File.WriteError!usize {
        const bytes_written = try self.file.write(bytes);
        self.bytes_written += @intCast(bytes_written);
        return bytes_written;
    }

    pub fn writeNotes(self: *Self, comptime T: type, dt: u64, notes: u128) !void {
        if (self.options.audio_format != .PCM) @panic("Cannot writeBeep to a non-PCM wav file.");
        if (self.options.num_channels != 1) @panic("Cannot writeBeep to a non-Mono wav file.");

        var buf_writer = std.io.bufferedWriter(self.file.writer());
        const w = buf_writer.writer();

        const sr = @as(f64, @floatFromInt(self.options.sample_rate));

        for (0..dt) |i| {
            const t = @as(f64, @floatFromInt(i)) / sr;
            var values: f64 = 0;
            var count: f64 = 0;

            for (0..128) |key| {
                const mask = @as(u128, 1) << @as(u7, @intCast(key));
                if (notes & mask == 0) continue;
                const frequency = 440 * std.math.pow(f64, 2, (@as(f64, @floatFromInt(key))-57)/12);
                values += std.math.sin(t * frequency * std.math.tau);
                count += 1;
            } 

            const sample: T = @intFromFloat(std.math.round((values / count) * std.math.maxInt(T)));
            try w.writeInt(T, sample, .little);
        }
    }

    pub fn flush(self: Self) !void {
        const beforePos = try self.file.getPos();

        // ensure file size is even
        const padding = self.bytes_written % 2;
        if (padding != 0) try self.file.writeAll(&.{0});
        // seek to beginning
        try self.file.seekTo(0);

        const bytes_per_second = self.options.sample_rate * self.options.num_channels * self.options.bits_per_sample / 8;
        const bytes_per_block = self.options.num_channels * self.options.bits_per_sample / 8;

        try writeHeader(self.file.writer().any(), .{
            .file_size = self.bytes_written + padding + WAV_HEADER_SIZE - 8,
            .audio_format = self.options.audio_format,
            .num_channels = self.options.num_channels,
            .sample_rate = self.options.sample_rate,
            .bytes_per_second = bytes_per_second,
            .bytes_per_block = bytes_per_block,
            .bits_per_sample = self.options.bits_per_sample,
            .data_size = self.bytes_written,
        });

        try self.file.seekTo(beforePos);
    }
};

pub const WavOptions = struct {
    audio_format: WavAudioFormat,
    num_channels: u16,
    sample_rate: u32,
    bits_per_sample: u16,
};

pub const Error = error{InvalidHeader};

pub const WAV_HEADER_SIZE: u32 = 0x2C;

pub const WavHeader = struct {
    file_size: u32,
    audio_format: WavAudioFormat,
    num_channels: u16,
    sample_rate: u32,
    bytes_per_second: u32,
    bytes_per_block: u16,
    bits_per_sample: u16,
    data_size: u32,
};

pub const WavAudioFormat = enum(u16) {
    PCM = 0x0001,
    IEEE_FLOAT = 0x0003,
    ALAW = 0x0006,
    MULAW = 0x0007,
    EXTENSIBLE = 0xFFFE,
};

pub fn readHeader(rdr: io.AnyReader) !WavHeader {
    if (!try rdr.isBytes("RIFF")) return Error.InvalidHeader;
    const file_size = try rdr.readInt(u32, .little);
    if (!try rdr.isBytes("WAVE")) return Error.InvalidHeader;
    if (!try rdr.isBytes("fmt ")) return Error.InvalidHeader;
    if (try rdr.readInt(u32, .little) != 16) return Error.InvalidHeader;
    const audio_format_int = try rdr.readInt(u16, .little);
    const audio_format = try std.meta.intToEnum(WavAudioFormat, audio_format_int);
    const num_channels = try rdr.readInt(u16, .little);
    const sample_rate = try rdr.readInt(u32, .little);
    const bytes_per_second = try rdr.readInt(u32, .little);
    const bytes_per_block = try rdr.readInt(u16, .little);
    const bits_per_sample = try rdr.readInt(u16, .little);
    if (!try rdr.isBytes("data")) return Error.InvalidHeader;
    const data_size = try rdr.readInt(u32, .little);

    return .{
        .file_size = file_size,
        .audio_format = audio_format,
        .num_channels = num_channels,
        .sample_rate = sample_rate,
        .bytes_per_second = bytes_per_second,
        .bytes_per_block = bytes_per_block,
        .bits_per_sample = bits_per_sample,
        .data_size = data_size,
    };
}

pub fn writeHeader(wtr: io.AnyWriter, options: WavHeader) !void {
    try wtr.writeAll("RIFF");
    try wtr.writeInt(u32, options.file_size, .little);
    try wtr.writeAll("WAVE");
    try wtr.writeAll("fmt ");
    try wtr.writeInt(u32, 16, .little);
    try wtr.writeInt(u16, @intFromEnum(options.audio_format), .little);
    try wtr.writeInt(u16, options.num_channels, .little);
    try wtr.writeInt(u32, options.sample_rate, .little);
    try wtr.writeInt(u32, options.bytes_per_second, .little);
    try wtr.writeInt(u16, options.bytes_per_block, .little);
    try wtr.writeInt(u16, options.bits_per_sample, .little);
    try wtr.writeAll("data");
    try wtr.writeInt(u32, options.data_size, .little);
}
