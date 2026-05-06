const std = @import("std");

const Endian = std.builtin.Endian;
const AnyReader = std.io.AnyReader;

pub const Error = error{
    InvalidMthdLength,
    InvalidMthdFormat0Tracks,
    InvalidChunkHeaderType,
    InvalidMMsgDataByte,
    InvalidMMsgStatus,
    InvalidMMsgType,
    InvalidMMetaEventType,
    ExpectedTrackMeta,
};

pub const MIDIChunk = union(MIDIChunkType) {
    MThd: MIDIChunkMThd,
    MTrk: MIDIChunkMTrk,
};

pub const MIDIChunkMThd = struct {
    length: u32,
    format: u16,
    num_trks: u16,
    division: MIDIDivsion,
};

pub const MIDIChunkMTrk = struct {
    length: u32,
};

pub const MIDIDivsion = packed struct(u16) {
    tag: u1,
    inn: packed union {
        ticks_per_quarter_note: u15,
        smpte: packed struct { smpte: u7, ticks_per_frame: u8 },
    },
};

pub const MIDITrackEvent = struct {
    delta_time: u64,
    message: MIDIMessage,
};

pub const Parser = struct {
    rdr: AnyReader,

    const Self = @This();

    pub fn init(rdr: AnyReader) Self {
        return .{ .rdr = rdr };
    }

    /// Read the next chunk in the MIDI file.
    ///
    /// # Examples
    /// Read a MIDI file.
    ///
    /// ```
    /// while (try parser.readChunk()) |_| {
    ///     .MThd => {},
    ///     .MTrk => while (try parser.readTrackEvent()) |_| {},
    /// }
    /// ```
    pub fn readChunk(self: *const Self) !?MIDIChunk {
        const rdr = self.*.rdr;
        const header = try readChunkHeader(rdr) orelse return null;
        switch (header.chunk_type) {
            .MThd => {
                if (header.length != 6) return error.InvalidMthdLength;
                const format = try rdr.readInt(u16, Endian.big);
                const num_trks = try rdr.readInt(u16, Endian.big);
                const division = try rdr.readInt(u16, Endian.big);

                if (format == 0 and num_trks != 1) {
                    return Error.InvalidMthdFormat0Tracks;
                }

                return .{ .MThd = .{
                    .length = header.length,
                    .format = format,
                    .num_trks = num_trks,
                    .division = @bitCast(division),
                } };
            },
            .MTrk => return .{ .MTrk = .{ .length = header.length } },
        }
    }

    pub fn readTrackEvent(self: *const Self) !?MIDITrackEvent {
        const delta_time = try readVariableLengthQuantity(self.rdr);
        const message = try readMIDIMessage(self.rdr);
        // End of Track
        switch (message) {
            .meta => |ev| if (ev.event_type == .EndOfTrack) return null,
            else => {},
        }
        return .{ .delta_time = delta_time, .message = message };
    }
};

pub fn keyToFrequency(key: u8) f64 {
    const semitone = @as(f64, @floatFromInt(key)) - 57;
    const freq = 440 * std.math.pow(f64, 2, semitone / 12);
    return freq;
}

pub fn keyName(key: u8) []const u8 {
    const OCTAVES = 11;
    const NOTES = 12;

    comptime var map: [OCTAVES][NOTES][]const u8 = undefined;

    comptime for (0..OCTAVES) |o| {
        for (0..NOTES) |n| {
            // +0x30 converts it to an ascii character
            switch (n % 12) {
                0 => map[o][n] = std.fmt.comptimePrint("C{}", .{o}),
                1 => map[o][n] = std.fmt.comptimePrint("C#{}", .{o}),
                2 => map[o][n] = std.fmt.comptimePrint("D{}", .{o}),
                3 => map[o][n] = std.fmt.comptimePrint("D#{}", .{o}),
                4 => map[o][n] = std.fmt.comptimePrint("E{}", .{o}),
                5 => map[o][n] = std.fmt.comptimePrint("F{}", .{o}),
                6 => map[o][n] = std.fmt.comptimePrint("F#{}", .{o}),
                7 => map[o][n] = std.fmt.comptimePrint("G{}", .{o}),
                8 => map[o][n] = std.fmt.comptimePrint("G#{}", .{o}),
                9 => map[o][n] = std.fmt.comptimePrint("A{}", .{o}),
                10 => map[o][n] = std.fmt.comptimePrint("A#{}", .{o}),
                11 => map[o][n] = std.fmt.comptimePrint("B{}", .{o}),
                else => unreachable,
            }
        }
    };

    const octave = key / 12;
    const note = key % 12;
    return map[octave][note];
}

const MIDIMessage = union(enum) {
    channel: MIDIChannelEvent,
    meta: MIDIMetaEvent,
};

fn readMIDIMessage(rdr: AnyReader) !MIDIMessage {
    const status = try rdr.readByte();
    if (status < 0xf0) {
        return .{ .channel = try readMIDIChannelEvent(status, rdr) };
    } else if (status == 0xf0) {
        return try readMIDISysexEvent(rdr);
    } else if (status == 0xff) {
        return try readMIDIMetaEvent(rdr);
    }
    return Error.InvalidMMsgType;
}

fn readMIDISysexEvent(rdr: AnyReader) !MIDIMessage {
    _ = rdr;
    @panic("TODO");
}

const MIDIMetaEvent = struct {
    event_type: MIDIMetaEventType,
    data: std.BoundedArray(u8, MAX_DATA_LEN),

    const MAX_DATA_LEN = 256;
};

const MIDIMetaEventType = enum(u8) {
    SequenceNumber = 0x00,
    TextEvent = 0x01,
    CopyrightNotice = 0x02,
    SequenceOrTrackName = 0x03,
    InstrumentName = 0x04,
    Lyric = 0x05,
    Marker = 0x06,
    CuePoint = 0x07,
    MIDIChannelPrefix = 0x20,
    EndOfTrack = 0x2F,
    SetTempo = 0x51,
    SMPTEOffset = 0x54,
    TimeSignature = 0x58,
    KeySignature = 0x59,
    SequencerSpecificMetaEvent = 0x7F,
    _,
};

fn readMIDIMetaEvent(rdr: AnyReader) !MIDIMessage {
    const event_type: MIDIMetaEventType = @enumFromInt(try rdr.readByte());
    const len = try rdr.readByte();
    var data = std.BoundedArray(u8, MIDIMetaEvent.MAX_DATA_LEN).init(len) catch unreachable;

    for (0..len) |i| {
        data.buffer[i] = try rdr.readByte();
    }

    return .{ .meta = .{ .event_type = event_type, .data = data } };
}

const MIDIChannelEvent = struct {
    channel: u4,
    data: MIDIChannelEventData,
};

const MIDIChannelEventData = union(enum) {
    note_off: struct { key: u7, velocity: u8 },
    note_on: struct { key: u7, velocity: u8 },
    polyphonic_key_pressure: struct { key: u8, pressure: u8 },
    control_change: struct { controller: u8, new_value: u8 },
    program_change: struct { program: u8 },
    channel_pressure: struct { pressure: u8 },
    pitch_wheel_change: struct { pitch: u16 },
    local_control_on,
    local_control_off,
    all_notes_off,
    omni_mode_off,
    omni_mode_on,
    mono_mode_on: struct { num_channels: u8 },
    poly_mode_on,
};

fn readMIDIChannelEvent(status: u8, rdr: AnyReader) !MIDIChannelEvent {
    const data = try readMIDIChannelMessageData(status >> 4, rdr) orelse return Error.InvalidMMsgStatus;
    return .{ .channel = @intCast(status & 0b1111), .data = data };
}

fn readMIDIChannelMessageData(message_type: u8, rdr: AnyReader) !?MIDIChannelEventData {
    switch (message_type) {
        0b1000 => {
            const key = try readMIDIMessageDataByte(rdr);
            const velocity = try readMIDIMessageDataByte(rdr);
            return .{ .note_off = .{ .key = key, .velocity = velocity } };
        },
        0b1001 => {
            const key = try readMIDIMessageDataByte(rdr);
            const velocity = try readMIDIMessageDataByte(rdr);
            return .{ .note_on = .{ .key = key, .velocity = velocity } };
        },
        0b1010 => {
            const key = try readMIDIMessageDataByte(rdr);
            const velocity = try readMIDIMessageDataByte(rdr);
            return .{ .note_off = .{ .key = key, .velocity = velocity } };
        },
        0b1011 => {
            const controller = try readMIDIMessageDataByte(rdr);
            const new_value = try readMIDIMessageDataByte(rdr);
            if (controller == 122 and new_value == 0) return .local_control_off;
            if (controller == 122 and new_value == 127) return .local_control_on;
            if (controller == 123 and new_value == 0) return .all_notes_off;
            if (controller == 124 and new_value == 0) return .omni_mode_off;
            if (controller == 125 and new_value == 0) return .omni_mode_on;
            if (controller == 126) return .{ .mono_mode_on = .{ .num_channels = new_value } };
            if (controller == 127 and new_value == 0) return .poly_mode_on;
            return .{ .control_change = .{ .controller = controller, .new_value = new_value } };
        },
        0b1100 => {
            const program = try readMIDIMessageDataByte(rdr);
            return .{ .program_change = .{ .program = program } };
        },
        0b1101 => {
            const pressure = try readMIDIMessageDataByte(rdr);
            return .{ .channel_pressure = .{ .pressure = pressure } };
        },
        0b1110 => {
            const pitch = try readMIDIMessageDataByte(rdr);
            return .{ .pitch_wheel_change = .{ .pitch = pitch } };
        },
        else => return null,
    }
}

fn readMIDIMessageDataByte(rdr: AnyReader) !u7 {
    const b = try rdr.readByte();
    if (b >> 7 != 0) return Error.InvalidMMsgDataByte;
    return @intCast(b);
}

fn readVariableLengthQuantity(rdr: AnyReader) !u64 {
    var value: u64 = 0;

    while (true) {
        const b = try rdr.readByte();
        value = (value << 7) | (b & 0x7f);
        if (b >> 7 == 0) return value;
    }
}

const MIDIChunkHeader = struct {
    chunk_type: MIDIChunkType,
    length: u32,
};

const MIDIChunkType = enum {
    MThd,
    MTrk,
};

fn readChunkHeader(rdr: AnyReader) !?MIDIChunkHeader {
    var chunk_type_string: [4]u8 = undefined;
    if (try rdr.readAll(&chunk_type_string) != 4) {
        return null;
    }

    const chunk_type = std.meta.stringToEnum(MIDIChunkType, &chunk_type_string) orelse return Error.InvalidChunkHeaderType;
    const length = try rdr.readInt(u32, Endian.big);

    return MIDIChunkHeader{ .chunk_type = chunk_type, .length = length };
}
