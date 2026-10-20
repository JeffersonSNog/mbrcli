const std = @import("std");
const mbr = @import("mbr");

pub const Kind = enum { empty, data, extended, gpt_protective };

pub const Chs = struct {
    cylinder: u16,
    head: u8,
    sector: u8,

    pub fn decode(bytes: *const [3]u8) Chs {
        return .{
            .head = bytes[0],
            .sector = bytes[1] & 0x3F,
            .cylinder = (@as(u16, bytes[1] & 0xC0) << 2) | bytes[2],
        };
    }
};

pub const Entry = struct {
    number: u8,
    boot_flag: u8,
    chs_start: Chs,
    type_code: u8,
    chs_end: Chs,
    lba_start: u32,
    sectors: u32,
    kind: Kind,

    pub fn startByte(self: Entry) u64 {
        return @as(u64, self.lba_start) * mbr.sector_size;
    }

    pub fn sizeBytes(self: Entry) u64 {
        return @as(u64, self.sectors) * mbr.sector_size;
    }

    pub fn endByte(self: Entry) u64 {
        return self.startByte() + self.sizeBytes();
    }

    pub fn endLba(self: Entry) ?u64 {
        if (self.sectors == 0) return null;
        return @as(u64, self.lba_start) + self.sectors - 1;
    }

    pub fn sizeMiB(self: Entry) f64 {
        return @as(f64, @floatFromInt(self.sizeBytes())) / 1048576.0;
    }
};

pub fn typeName(code: u8) ?[]const u8 {
    return switch (code) {
        0x01 => "FAT12",
        0x04 => "FAT16 <32M",
        0x05 => "Estendida",
        0x06 => "FAT16",
        0x07 => "HPFS/NTFS/exFAT",
        0x0B => "W95 FAT32",
        0x0C => "W95 FAT32 (LBA)",
        0x0E => "W95 FAT16 (LBA)",
        0x0F => "W95 Estendida (LBA)",
        0x82 => "Linux swap / Solaris",
        0x83 => "Linux",
        0x85 => "Linux estendida",
        0x8E => "Linux LVM",
        0xEE => "GPT protetor",
        0xEF => "EFI (FAT-12/16/32)",
        else => null,
    };
}

pub fn kindOf(code: u8) Kind {
    return switch (code) {
        0x05, 0x0F, 0x85 => .extended,
        0xEE => .gpt_protective,
        else => .data,
    };
}

pub fn decodeEntry(number: u8, bytes: *const [mbr.entry_size]u8) Entry {
    const empty = std.mem.allEqual(u8, bytes, 0);
    return .{
        .number = number,
        .boot_flag = bytes[0],
        .chs_start = Chs.decode(bytes[1..4]),
        .type_code = bytes[4],
        .chs_end = Chs.decode(bytes[5..8]),
        .lba_start = mbr.readU32Le(bytes[8..12]),
        .sectors = mbr.readU32Le(bytes[12..16]),
        .kind = if (empty) .empty else kindOf(bytes[4]),
    };
}

pub fn decode(m: *const mbr.Mbr) [mbr.entry_count]Entry {
    var entries: [mbr.entry_count]Entry = undefined;
    for (&entries, 0..) |*entry, i| {
        entry.* = decodeEntry(@intCast(i + 1), m.entryBytes(i));
    }
    return entries;
}

fn writeEntry(w: *std.Io.Writer, e: Entry) !void {
    try w.print("\nPartição {d}\n", .{e.number});
    switch (e.boot_flag) {
        0x80 => try w.writeAll("  Inicializável: sim\n"),
        0x00 => try w.writeAll("  Inicializável: não\n"),
        else => try w.print("  Inicializável: valor inesperado (0x{X:0>2})\n", .{e.boot_flag}),
    }
    try w.print("  Tipo: 0x{X:0>2} ({s})\n", .{ e.type_code, typeName(e.type_code) orelse "desconhecido" });
    switch (e.kind) {
        .extended => try w.writeAll("  Classe: partição estendida (EBRs não interpretados)\n"),
        .gpt_protective => try w.writeAll("  Classe: MBR protetor de GPT (tabela GPT não interpretada)\n"),
        else => try w.writeAll("  Classe: dados\n"),
    }
    try w.print("  CHS inicial: {d}/{d}/{d}\n", .{ e.chs_start.cylinder, e.chs_start.head, e.chs_start.sector });
    try w.print("  CHS final: {d}/{d}/{d}\n", .{ e.chs_end.cylinder, e.chs_end.head, e.chs_end.sector });
    try w.print("  LBA inicial: {d}\n", .{e.lba_start});
    if (e.endLba()) |end| {
        try w.print("  LBA final: {d}\n", .{end});
    } else {
        try w.writeAll("  LBA final: -\n");
    }
    try w.print("  Setores: {d}\n", .{e.sectors});
    try w.print("  Offset inicial: {d} bytes\n", .{e.startByte()});
    try w.print("  Tamanho: {d} bytes ({d:.2} MiB)\n", .{ e.sizeBytes(), e.sizeMiB() });
}

pub fn writePartitions(w: *std.Io.Writer, entries: *const [mbr.entry_count]Entry) !void {
    var empty: [mbr.entry_count]u8 = undefined;
    var empty_len: usize = 0;
    for (entries) |e| {
        if (e.kind == .empty) {
            empty[empty_len] = e.number;
            empty_len += 1;
        } else {
            try writeEntry(w, e);
        }
    }
    if (empty_len == 0) return;
    try w.writeAll(if (empty_len == 1) "\nPartição " else "\nPartições ");
    for (empty[0..empty_len], 0..) |n, i| {
        if (i > 0) try w.writeAll(if (i == empty_len - 1) " e " else ", ");
        try w.print("{d}", .{n});
    }
    try w.writeAll(if (empty_len == 1) ": vazia\n" else ": vazias\n");
}
