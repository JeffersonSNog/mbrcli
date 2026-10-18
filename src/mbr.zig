const std = @import("std");

pub const sector_size: u64 = 512;
pub const disk_id_offset = 440;
pub const table_offset = 446;
pub const entry_size = 16;
pub const entry_count = 4;
pub const signature_offset = 510;

pub fn readU16Le(bytes: []const u8) u16 {
    return @as(u16, bytes[0]) | (@as(u16, bytes[1]) << 8);
}

pub fn readU32Le(bytes: []const u8) u32 {
    return @as(u32, bytes[0]) |
        (@as(u32, bytes[1]) << 8) |
        (@as(u32, bytes[2]) << 16) |
        (@as(u32, bytes[3]) << 24);
}

pub const Mbr = struct {
    bytes: [sector_size]u8,

    pub fn signature(self: *const Mbr) [2]u8 {
        return .{ self.bytes[signature_offset], self.bytes[signature_offset + 1] };
    }

    pub fn hasValidSignature(self: *const Mbr) bool {
        return readU16Le(self.bytes[signature_offset..]) == 0xAA55;
    }

    pub fn diskId(self: *const Mbr) u32 {
        return readU32Le(self.bytes[disk_id_offset..]);
    }

    pub fn entryBytes(self: *const Mbr, index: usize) *const [entry_size]u8 {
        return self.bytes[table_offset + index * entry_size ..][0..entry_size];
    }
};

pub const Image = struct {
    mbr: Mbr,
    size: u64,
};

pub fn parse(bytes: []const u8) error{Truncated}!Mbr {
    if (bytes.len < sector_size) return error.Truncated;
    var result: Mbr = undefined;
    @memcpy(&result.bytes, bytes[0..sector_size]);
    return result;
}

pub fn loadFrom(io: std.Io, dir: std.Io.Dir, path: []const u8) !Image {
    const file = try dir.openFile(io, path, .{ .mode = .read_only });
    defer file.close(io);
    const info = try file.stat(io);
    if (info.kind != .file) return error.NotAFile;
    var buffer: [sector_size]u8 = undefined;
    const read = try file.readPositionalAll(io, &buffer, 0);
    return .{ .mbr = try parse(buffer[0..read]), .size = info.size };
}

pub fn load(io: std.Io, path: []const u8) !Image {
    return loadFrom(io, std.Io.Dir.cwd(), path);
}

pub fn errorMessage(err: anyerror) []const u8 {
    return switch (err) {
        error.FileNotFound => "arquivo não encontrado",
        error.AccessDenied, error.PermissionDenied => "sem permissão de leitura",
        error.IsDir, error.NotAFile => "o caminho não é um arquivo regular",
        error.Truncated => "arquivo menor que 512 bytes, MBR incompleto",
        error.BadPathName, error.NameTooLong => "caminho inválido",
        else => "falha ao ler o arquivo",
    };
}

pub fn writeHeader(w: *std.Io.Writer, path: []const u8, image: *const Image) !void {
    const sig = image.mbr.signature();
    try w.print("MBR Inspector\n", .{});
    try w.print("Arquivo: {s}\n", .{path});
    try w.print("Tamanho da imagem: {d} bytes\n", .{image.size});
    if (image.mbr.hasValidSignature()) {
        try w.print("Assinatura: válida (55 AA)\n", .{});
    } else {
        try w.print("Assinatura: inválida ({X:0>2} {X:0>2}, esperado 55 AA)\n", .{ sig[0], sig[1] });
    }
    try w.print("Identificador do disco: 0x{X:0>8}\n", .{image.mbr.diskId()});
}
