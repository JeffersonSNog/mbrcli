const std = @import("std");
const mbr = @import("mbr");
const partition = @import("partition");
const helpers = @import("helpers.zig");

const testing = std.testing;

fn decodeBytes(bytes: *const [512]u8) ![4]partition.Entry {
    const m = try mbr.parse(bytes);
    return partition.decode(&m);
}

fn render(entries: *const [4]partition.Entry, buffer: []u8) ![]const u8 {
    var w: std.Io.Writer = .fixed(buffer);
    try partition.writePartitions(&w, entries);
    return w.buffered();
}

test "MBR válido sem partições tem quatro entradas vazias" {
    const bytes = helpers.emptyMbr(0);
    const entries = try decodeBytes(&bytes);
    for (entries, 1..) |e, i| {
        try testing.expectEqual(partition.Kind.empty, e.kind);
        try testing.expectEqual(@as(u8, @intCast(i)), e.number);
    }
    var buffer: [256]u8 = undefined;
    try testing.expectEqualStrings("\nPartições 1, 2, 3 e 4: vazias\n", try render(&entries, &buffer));
}

test "uma partição válida" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x80, 0x83, 2048, 204800);
    const entries = try decodeBytes(&bytes);
    const e = entries[0];
    try testing.expectEqual(partition.Kind.data, e.kind);
    try testing.expectEqual(@as(u8, 0x80), e.boot_flag);
    try testing.expectEqual(@as(u32, 2048), e.lba_start);
    try testing.expectEqual(@as(u32, 204800), e.sectors);
    try testing.expectEqual(@as(u64, 1048576), e.startByte());
    try testing.expectEqual(@as(u64, 104857600), e.sizeBytes());
    try testing.expectEqual(@as(?u64, 206847), e.endLba());
    try testing.expectEqual(@as(f64, 100.0), e.sizeMiB());

    var buffer: [1024]u8 = undefined;
    const out = try render(&entries, &buffer);
    try testing.expect(std.mem.indexOf(u8, out, "Inicializável: sim") != null);
    try testing.expect(std.mem.indexOf(u8, out, "Tipo: 0x83 (Linux)") != null);
    try testing.expect(std.mem.indexOf(u8, out, "Partições 2, 3 e 4: vazias") != null);
}

test "quatro entradas de partição" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x80, 0x07, 2048, 1000);
    helpers.setEntry(&bytes, 1, 0x00, 0x0C, 3048, 1000);
    helpers.setEntry(&bytes, 2, 0x00, 0x05, 4048, 2000);
    helpers.setEntry(&bytes, 3, 0x00, 0xEE, 1, 100);
    const entries = try decodeBytes(&bytes);
    try testing.expectEqual(partition.Kind.data, entries[0].kind);
    try testing.expectEqual(partition.Kind.data, entries[1].kind);
    try testing.expectEqual(partition.Kind.extended, entries[2].kind);
    try testing.expectEqual(partition.Kind.gpt_protective, entries[3].kind);
    try testing.expectEqual(@as(u32, 3048), entries[1].lba_start);

    var buffer: [4096]u8 = undefined;
    const out = try render(&entries, &buffer);
    try testing.expect(std.mem.indexOf(u8, out, "Partição 4\n") != null);
    try testing.expect(std.mem.indexOf(u8, out, "vazia") == null);
}

test "tipos de partição conhecidos e desconhecidos" {
    const required = [_]u8{ 0x07, 0x0B, 0x0C, 0x82, 0x83, 0x05, 0x0F, 0x85, 0xEE };
    for (required) |code| try testing.expect(partition.typeName(code) != null);
    try testing.expectEqual(@as(?[]const u8, null), partition.typeName(0x42));
    try testing.expectEqual(partition.Kind.data, partition.kindOf(0x42));
    try testing.expectEqual(partition.Kind.extended, partition.kindOf(0x0F));
    try testing.expectEqual(partition.Kind.extended, partition.kindOf(0x85));
    try testing.expectEqual(partition.Kind.gpt_protective, partition.kindOf(0xEE));
}

test "entrada com tamanho zero não é vazia" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 1, 0x00, 0x83, 0, 0);
    const entries = try decodeBytes(&bytes);
    try testing.expectEqual(partition.Kind.data, entries[1].kind);
    try testing.expectEqual(@as(?u64, null), entries[1].endLba());
    try testing.expectEqual(partition.Kind.empty, entries[0].kind);
}

test "cálculos sem overflow com valores máximos" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x00, 0x83, 0xFFFFFFFF, 0xFFFFFFFF);
    const e = (try decodeBytes(&bytes))[0];
    try testing.expectEqual(@as(u64, 0xFFFFFFFF) * 512, e.startByte());
    try testing.expectEqual(@as(u64, 0xFFFFFFFF) * 512, e.sizeBytes());
    try testing.expectEqual(@as(?u64, 0x1FFFFFFFD), e.endLba());
    try testing.expectEqual(@as(u64, 0x1FFFFFFFE) * 512, e.endByte());
}

test "decodificação CHS" {
    const chs = partition.Chs.decode(&.{ 0xFE, 0xFF, 0xFF });
    try testing.expectEqual(@as(u16, 1023), chs.cylinder);
    try testing.expectEqual(@as(u8, 254), chs.head);
    try testing.expectEqual(@as(u8, 63), chs.sector);
}
