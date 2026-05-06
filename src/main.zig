const std = @import("std");
const midi2arduino = @import("midi2arduino");
const wav = midi2arduino.wav;
const lzw = midi2arduino.lzw;
const midi = midi2arduino.midi;
const ArrayListSeekableStream = midi2arduino.ArrayListSeekableStream;

pub fn main() !void {
    const args = parseArgs() orelse {
        printUsage();
        return;
    };

    const subcommand = args.subcommand;
    const inFilePath = args.inFilePath;
    const outFilePath = args.outFilePath;

    switch (subcommand) {
        .synth => try synth(inFilePath, outFilePath.?),
        .pcm2wav => try pcm2wav(inFilePath, outFilePath.?),
        .synthvirt => try synthvirt(inFilePath),
        .genino => {
            std.debug.assert(outFilePath == null);
            try genino(inFilePath);
        },
        .dumpwav => {
            std.debug.assert(outFilePath == null);
            try dumpwav(inFilePath);
        },
    }
}

fn synthvirt(outFilePath: [:0]const u8) !void {
    const file = try std.fs.cwd().createFileZ(outFilePath, .{});
    try midi2arduino.synthvirt(file);
}

fn pcm2wav(inFilePath: [:0]const u8, outFilePath: [:0]const u8) !void {
    const file = try std.fs.cwd().createFileZ(outFilePath, .{});
    defer file.close();

    var wav_file = try wav.WavFileWriter.open(file, .{
        .audio_format = .PCM,
        .bits_per_sample = 8,
        .num_channels = 1,
        .sample_rate = 8192,
    });

    const in = try std.fs.cwd().openFileZ(inFilePath, .{});
    const in_rdr = in.reader();

    var backingBuf: [128]u8 = undefined;
    while (try in_rdr.readUntilDelimiterOrEof(&backingBuf, '\n')) |line| {
        const sample = try std.fmt.parseInt(u8, line, 10);
        try wav_file.writer().writeAll(&[_]u8{sample});
    }

    try wav_file.flush();
}

fn dumpwav(inFilePath: [:0]const u8) !void {
    const wav_file = try std.fs.cwd().openFile(inFilePath, .{});
    defer wav_file.close();
    const wav_rdr = wav_file.reader();

    const header = try wav.readHeader(wav_rdr.any());
    std.debug.print("file_size: {}\n", .{header.file_size});
    std.debug.print("audio_format: {}\n", .{header.audio_format});
    std.debug.print("num_channels: {}\n", .{header.num_channels});
    std.debug.print("sample_rate: {}\n", .{header.sample_rate});
    std.debug.print("bytes_per_second: {}\n", .{header.bytes_per_second});
    std.debug.print("bytes_per_block: {}\n", .{header.bytes_per_block});
    std.debug.print("bits_per_sample: {}\n", .{header.bits_per_sample});
    std.debug.print("data_size: {}\n", .{header.data_size});
    std.debug.print("\n", .{});

    while (wav_rdr.readByte() catch |e| switch (e) {
        error.EndOfStream => null,
        else => return e,
    }) |b| {
        std.debug.print("{},", .{b});
    }
}

fn genino(inFilePath: [:0]const u8) !void {
    const midi_file = try std.fs.cwd().openFile(inFilePath, .{});
    defer midi_file.close();

    const midi_rdr = midi_file.reader();
    const midi_parser = midi.Parser.init(midi_rdr.any());

    const header_chunk = try midi_parser.readChunk() orelse @panic("Missing MThd header");
    const header = if (header_chunk == .MThd) header_chunk.MThd else @panic("Not MThd in first chunk.");

    if (header.format != 1) @panic("Only MIDI format 1 is supported.");
    if (header.division.tag != 0) @panic("Only MIDI ticks per quarter note time division is supported.");

    const p2_sample_rate = 14;
    const sample_rate = 1 << p2_sample_rate;
    const ticks_per_quarter_note = header.division.inn.ticks_per_quarter_note;

    const Key = struct {
        time: u64,
        on: bool,
        channel: u4,
        key: u7,
    };

    const ally = std.heap.page_allocator;
    var keys: std.ArrayList(Key) = .init(ally);

    while (try midi_parser.readChunk()) |_| {
        var t: u64 = 0;

        while (try midi_parser.readTrackEvent()) |ev| {
            t += midi_to_samples(sample_rate, ticks_per_quarter_note, ev.delta_time);

            if (ev.message == .channel) {
                switch (ev.message.channel.data) {
                    .note_on => |n| try keys.append(.{
                        .time = t,
                        .on = true,
                        .channel = ev.message.channel.channel,
                        .key = n.key,
                    }),
                    .note_off => |n| try keys.append(.{
                        .time = t,
                        .on = false,
                        .channel = ev.message.channel.channel,
                        .key = n.key,
                    }),
                    else => {},
                }
            }
        }
    }

    std.mem.sort(Key, keys.items, .{}, struct {
        fn lessThanFn(_: @TypeOf(.{}), a: Key, b: Key) bool {
            return a.time < b.time;
        }
    }.lessThanFn);

    var packed_midi: std.ArrayList(u8) = .init(ally);
    var current_notes: u128 = 0;
    const out = packed_midi.writer();

    var lastTime: u64 = 0;
    for (keys.items) |key| {
        const delta_time: u32 = @intCast(key.time - lastTime);
        if (delta_time & (1 << 31) != 0) @panic("delta_time too long");
        if (delta_time != 0) {
            try out.writeInt(u8, @popCount(current_notes), .big);
            for (0..128) |i| {
                const idx: u7 = @intCast(i);
                const mask: u128 = @as(u128, 1) << idx;
                if (current_notes & mask != 0) {
                    try out.writeInt(u8, idx, .big);
                }
            }
            try out.writeInt(u32, delta_time, .big);
        }

        if (key.on) {
            current_notes |= @as(u128, 1) << key.key;
        } else {
            current_notes &= ~(@as(u128, 1) << key.key);
        }

        lastTime = key.time;
    }

    var audio_data: std.ArrayList(u8) = .init(ally);
    defer audio_data.deinit();
    var audio_stream: ArrayListSeekableStream = .init(&audio_data);

    try lzw.compress(ally, packed_midi.items, &audio_stream);

    const stdout = std.io.getStdOut();
    try stdout.writer().print("#include \"pgmutils.h\"\n// clang-format off\n\n", .{});
    try stdout.writer().print("const unsigned int SAMPLE_RATE = {};\n", .{sample_rate});
    try stdout.writer().print("const unsigned int P2_SAMPLE_RATE = {};\n\n", .{p2_sample_rate});
    try stdout.writer().print("PGM_DEF(uint8_t, audio_data,\n    ", .{});
    for (audio_data.items) |b| {
        try stdout.writer().print("{},", .{b});
    }
    try stdout.writer().print("\n);\n\n", .{});

    try stdout.writer().print("PGM_DEF(uint16_t, frequency_table,\n    ", .{});
    for (midi2arduino.calculateFrequencyTable()) |value| {
        try stdout.writer().print("{},", .{value});
    }
    try stdout.writer().print("\n);\n\n", .{});

    try stdout.writer().print("PGM_DEF(uint8_t, sin_table,\n    ", .{});
    for (midi2arduino.calculateSinTable()) |value| {
        try stdout.writer().print("{},", .{value});
    }
    try stdout.writer().print("\n);\n\n", .{});

    try stdout.writer().print("// clang-format on\n", .{});
}

fn synth(inFilePath: [:0]const u8, outFilePath: [:0]const u8) !void {
    const midi_file = try std.fs.cwd().openFile(inFilePath, .{});
    defer midi_file.close();

    const midi_rdr = midi_file.reader();
    const midi_parser = midi.Parser.init(midi_rdr.any());

    const header_chunk = try midi_parser.readChunk() orelse @panic("Missing MThd header");
    const header = if (header_chunk == .MThd) header_chunk.MThd else @panic("Not MThd in first chunk.");

    if (header.format != 1) @panic("Only MIDI format 1 is supported.");
    if (header.division.tag != 0) @panic("Only MIDI ticks per quarter note time division is supported.");

    const sample_rate = 8000;
    const sample_type = i8;
    const ticks_per_quarter_note = header.division.inn.ticks_per_quarter_note;

    const AudioSample = struct {
        sample: f64,
        sample_count: f64,
    };

    const ally = std.heap.page_allocator;
    var samples = try std.ArrayList(AudioSample).initCapacity(ally, 4 * 1024 * 1024);
    defer samples.deinit();

    while (try midi_parser.readChunk()) |_| {
        var notes = buildNoteTable();
        var sample_idx: usize = 0;

        while (try midi_parser.readTrackEvent()) |ev| {
            const dt: u64 = midi_to_samples(sample_rate, ticks_per_quarter_note, ev.delta_time);

            for (0..dt) |i| {
                if (sample_idx + i == samples.items.len) try samples.append(.{ .sample = 0, .sample_count = 0 });
            }

            for (0..128) |n| {
                if (notes[n].is_pressed) {
                    for (0..dt) |i| {
                        samples.items[sample_idx + i].sample += notes[n].getSample(sample_rate);
                        samples.items[sample_idx + i].sample_count += 1;
                        notes[n].time += 1;
                    }
                }
            }

            sample_idx += dt;

            if (ev.message == .channel) {
                switch (ev.message.channel.data) {
                    .note_on => |n| {
                        notes[n.key].is_pressed = true;
                    },
                    .note_off => |n| {
                        notes[n.key].is_pressed = false;
                        notes[n.key].time = 0;
                    },
                    else => {},
                }
            }
        }
    }

    const wav_file = try std.fs.cwd().createFileZ(outFilePath, .{});
    defer wav_file.close();

    var wav_writer = try wav.WavFileWriter.open(wav_file, .{
        .audio_format = .PCM,
        .bits_per_sample = @sizeOf(sample_type) * 8,
        .num_channels = 1,
        .sample_rate = sample_rate,
    });

    for (samples.items) |sample| {
        const sample_float = sample.sample / sample.sample_count;
        const sample_int: sample_type = @intFromFloat(sample_float * std.math.maxInt(sample_type));
        const sample_uint = @addWithOverflow(@addWithOverflow(sample_int, std.math.maxInt(sample_type)).@"0", 1).@"0";
        try wav_writer.writer().writeInt(sample_type, sample_uint, .little);
    }

    try wav_writer.flush();
}

const Note = struct {
    frequency: f64,
    is_pressed: bool,
    time: u64,

    fn getSample(self: Note, ticks_per_second: u64) f64 {
        const time = @as(f64, @floatFromInt(self.time)) / @as(f64, @floatFromInt(ticks_per_second));
        const phase = time * self.frequency * std.math.tau;
        var amplitude: f64 = 1;
        // adds a bit of a fade-in effect
        if (time < 0.1) {
            amplitude = time * 10;
        }
        return std.math.sin(phase) * amplitude;
    }
};

fn buildNoteTable() [128]Note {
    var notes: [128]Note = undefined;

    for (0..128) |i| {
        const semitone = @as(f64, @floatFromInt(i)) - 57;
        const freq = 440 * std.math.pow(f64, 2, semitone / 12);
        notes[i] = .{ .frequency = freq, .is_pressed = false, .time = 0 };
    }

    return notes;
}

inline fn midi_to_samples(sr: comptime_int, tpq: u15, dt: u64) u64 {
    return (dt * sr) / (tpq * 4);
}

const Args = struct {
    subcommand: SubcommandType,
    inFilePath: [:0]const u8,
    outFilePath: ?[:0]const u8,
};

const SubcommandType = enum {
    synth,
    genino,
    dumpwav,
    pcm2wav,
    synthvirt,
};

fn parseArgs() ?Args {
    var args = std.process.args();
    _ = args.skip();

    const subcommand_str = args.next() orelse {
        std.debug.print("Missing command argument.\n\n", .{});
        return null;
    };

    var subcommand: SubcommandType = undefined;
    if (std.mem.orderZ(u8, subcommand_str, "synth" ++ .{0}) == .eq) {
        subcommand = .synth;
    } else if (std.mem.orderZ(u8, subcommand_str, "genino" ++ .{0}) == .eq) {
        subcommand = .genino;
    } else if (std.mem.orderZ(u8, subcommand_str, "dumpwav" ++ .{0}) == .eq) {
        subcommand = .dumpwav;
    } else if (std.mem.orderZ(u8, subcommand_str, "pcm2wav" ++ .{0}) == .eq) {
        subcommand = .pcm2wav;
    } else if (std.mem.orderZ(u8, subcommand_str, "synthvirt" ++ .{0}) == .eq) {
        subcommand = .synthvirt;
    } else {
        std.debug.print("Unknown subcommand '{s}'\n\n", .{subcommand_str});
        return null;
    }

    const inFilePath = args.next() orelse {
        std.debug.print("Missing in file argument.\n\n", .{});
        return null;
    };

    var outFilePath: ?[:0]const u8 = null;
    if (subcommand == .synth or subcommand == .pcm2wav) {
        outFilePath = args.next() orelse {
            std.debug.print("Missing out file argument.\n\n", .{});
            return null;
        };
    }

    if (args.next() != null) {
        std.debug.print("Too many arguments.\n\n", .{});
        return null;
    }

    return .{
        .subcommand = subcommand,
        .inFilePath = inFilePath,
        .outFilePath = outFilePath,
    };
}

pub fn printUsage() void {
    std.debug.print("Usage: midi2arduino synth [INFILE] [OUTFILE]\n", .{});
    std.debug.print("Synthesize a MIDI file to a .wav audio file.\n", .{});
    std.debug.print("\n", .{});
    std.debug.print("Usage: midi2arduino synthvirt [OUTFILE]\n", .{});
    std.debug.print("Emulate the arduino and synthesize what a MIDI file would sound like on it to a .wav file.\n", .{});
    std.debug.print("\n", .{});
    std.debug.print("Usage: midi2arduino genino [INFILE]\n", .{});
    std.debug.print("Convert a MIDI file to the src/c/data.h file that the arduino uses to play audio. Writes to stdout.\n", .{});
    std.debug.print("\n", .{});
    std.debug.print("Usage: midi2arduino dumpwav [INFILE]\n", .{});
    std.debug.print("Dump the data in a WAV file. Writes to stdout.\n", .{});
    std.debug.print("\n", .{});
    std.debug.print("Usage: midi2arduino pcm2wav [INFILE] [OUTFILE]\n", .{});
    std.debug.print("Convert PCM data to a WAV file.\n", .{});
}
