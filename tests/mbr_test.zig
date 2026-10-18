const std = @import("std");
const mbr = @import("mbr");
const helpers = @import("helpers.zig");

const testing = std.testing;

test "conversão little-endian de 16 e 32 bits" {
    try testing.expectEqual(@as(u32, 2048), mbr.readU32Le(&.{ 0x00, 0x08, 0x00, 0x00 }));
    try testing.expectEqual(@as(u32, 0xA1B2C3D4), mbr.readU32Le(&.{ 0xD4, 0xC3, 0xB2, 0xA1 }));
    try testing.expectEqual(@as(u32, 0xFFFFFFFF), mbr.readU32Le(&.{ 0xFF, 0xFF, 0xFF, 0xFF }));
    try testing.expectEqual(@as(u16, 0xAA55), mbr.readU16Le(&.{ 0x55, 0xAA }));
}

test "MBR válido sem partições" {
    const bytes = helpers.emptyMbr(0xA1B2C3D4);
    const m = try mbr.parse(&bytes);
    try testing.expect(m.hasValidSignature());
    try testing.expectEqual(@as(u32, 0xA1B2C3D4), m.diskId());
}

test "assinatura inválida" {
    var bytes = helpers.emptyMbr(0);
    bytes[510] = 0x00;
    bytes[511] = 0x00;
    const m = try mbr.parse(&bytes);
    try testing.expect(!m.hasValidSignature());

    bytes[510] = 0xAA;
    bytes[511] = 0x55;
    const swapped = try mbr.parse(&bytes);
    try testing.expect(!swapped.hasValidSignature());
}

test "arquivo truncado em memória" {
    const bytes = helpers.emptyMbr(0);
    try testing.expectError(error.Truncated, mbr.parse(bytes[0..511]));
    try testing.expectError(error.Truncated, mbr.parse(&.{}));
}

test "leitura de arquivo truncado, válido e inexistente" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;

    const bytes = helpers.emptyMbr(0x12345678);
    try tmp.dir.writeFile(io, .{ .sub_path = "curto.img", .data = bytes[0..100] });
    try testing.expectError(error.Truncated, mbr.loadFrom(io, tmp.dir, "curto.img"));

    var full = [_]u8{0} ** 2048;
    @memcpy(full[0..512], &bytes);
    try tmp.dir.writeFile(io, .{ .sub_path = "ok.img", .data = &full });
    const image = try mbr.loadFrom(io, tmp.dir, "ok.img");
    try testing.expectEqual(@as(u64, 2048), image.size);
    try testing.expectEqual(@as(u32, 0x12345678), image.mbr.diskId());

    try testing.expectError(error.FileNotFound, mbr.loadFrom(io, tmp.dir, "nao-existe.img"));
}

test "cabeçalho do relatório" {
    const bytes = helpers.emptyMbr(0xA1B2C3D4);
    const image: mbr.Image = .{ .mbr = try mbr.parse(&bytes), .size = 512 };
    var buffer: [512]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try mbr.writeHeader(&w, "disco.img", &image);
    const out = w.buffered();
    try testing.expect(std.mem.indexOf(u8, out, "Assinatura: válida (55 AA)") != null);
    try testing.expect(std.mem.indexOf(u8, out, "0xA1B2C3D4") != null);
}

test "mensagens de erro" {
    try testing.expectEqualStrings("arquivo não encontrado", mbr.errorMessage(error.FileNotFound));
    try testing.expectEqualStrings("sem permissão de leitura", mbr.errorMessage(error.AccessDenied));
}
