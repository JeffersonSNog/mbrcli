const std = @import("std");
const mbr = @import("mbr");
const partition = @import("partition");
const validation = @import("validation");
const helpers = @import("helpers.zig");

const testing = std.testing;

const mib: u64 = 1048576;

fn checkBytes(bytes: *const [512]u8, image_size: u64) !validation.Report {
    const m = try mbr.parse(bytes);
    const entries = partition.decode(&m);
    return validation.check(&entries, image_size);
}

test "MBR válido sem partições não gera diagnósticos" {
    const bytes = helpers.emptyMbr(0);
    const report = try checkBytes(&bytes, mib);
    try testing.expectEqual(@as(usize, 0), report.len);
}

test "uma partição válida não gera diagnósticos" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x80, 0x83, 2048, 2048);
    const report = try checkBytes(&bytes, 2 * mib);
    try testing.expectEqual(@as(usize, 0), report.len);
}

test "quatro partições válidas sem sobreposição" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x80, 0x07, 2048, 1024);
    helpers.setEntry(&bytes, 1, 0x00, 0x0B, 3072, 1024);
    helpers.setEntry(&bytes, 2, 0x00, 0x82, 4096, 1024);
    helpers.setEntry(&bytes, 3, 0x00, 0x83, 5120, 1024);
    const report = try checkBytes(&bytes, 6144 * 512);
    try testing.expectEqual(@as(usize, 0), report.len);
}

test "flag de boot inesperada" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x7F, 0x83, 2048, 100);
    const report = try checkBytes(&bytes, 2 * mib);
    try testing.expectEqual(@as(usize, 1), report.count(.unexpected_boot_flag));
    try testing.expectEqual(@as(u8, 0x7F), report.slice()[0].unexpected_boot_flag.flag);
}

test "intervalos sobrepostos" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x00, 0x83, 2048, 2048);
    helpers.setEntry(&bytes, 1, 0x00, 0x83, 4095, 100);
    helpers.setEntry(&bytes, 2, 0x00, 0x83, 4096, 100);
    const report = try checkBytes(&bytes, 4 * mib);
    try testing.expectEqual(@as(usize, 2), report.count(.overlap));
    try testing.expectEqual(@as(u8, 1), report.slice()[0].overlap.first);
    try testing.expectEqual(@as(u8, 2), report.slice()[0].overlap.second);
    try testing.expectEqual(@as(u8, 2), report.slice()[1].overlap.first);
    try testing.expectEqual(@as(u8, 3), report.slice()[1].overlap.second);
}

test "partições adjacentes não se sobrepõem" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x00, 0x83, 2048, 2048);
    helpers.setEntry(&bytes, 1, 0x00, 0x83, 4096, 2048);
    const report = try checkBytes(&bytes, 4 * mib);
    try testing.expectEqual(@as(usize, 0), report.count(.overlap));
}

test "estendida e GPT protetor não entram na verificação de sobreposição" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x00, 0x83, 2048, 2048);
    helpers.setEntry(&bytes, 1, 0x00, 0x05, 2048, 4096);
    helpers.setEntry(&bytes, 2, 0x00, 0xEE, 1, 8191);
    const report = try checkBytes(&bytes, 4 * mib);
    try testing.expectEqual(@as(usize, 0), report.count(.overlap));
}

test "partição que termina além da imagem" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x00, 0x83, 2048, 4096);
    const report = try checkBytes(&bytes, 2 * mib);
    try testing.expectEqual(@as(usize, 1), report.count(.beyond_image));
    try testing.expectEqual(@as(u64, 6144 * 512), report.slice()[0].beyond_image.end_byte);
}

test "partição que termina exatamente no fim da imagem" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x00, 0x83, 2048, 2048);
    const report = try checkBytes(&bytes, 2 * mib);
    try testing.expectEqual(@as(usize, 0), report.count(.beyond_image));
}

test "entrada não vazia com zero setores" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x00, 0x83, 2048, 0);
    const report = try checkBytes(&bytes, 2 * mib);
    try testing.expectEqual(@as(usize, 1), report.count(.zero_sectors));
    try testing.expectEqual(@as(usize, 1), report.len);
}

test "intervalo que inclui o setor 0" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x00, 0x83, 0, 100);
    const report = try checkBytes(&bytes, 2 * mib);
    try testing.expectEqual(@as(usize, 1), report.count(.includes_sector_zero));
}

test "valores máximos não causam overflow" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x00, 0x83, 0xFFFFFFFF, 0xFFFFFFFF);
    helpers.setEntry(&bytes, 1, 0x00, 0x83, 0xFFFFFFF0, 0xFFFFFFFF);
    const report = try checkBytes(&bytes, mib);
    try testing.expectEqual(@as(usize, 2), report.count(.beyond_image));
    try testing.expectEqual(@as(usize, 1), report.count(.overlap));
}

test "texto dos diagnósticos" {
    var bytes = helpers.emptyMbr(0);
    helpers.setEntry(&bytes, 0, 0x01, 0x83, 0, 100);
    const report = try checkBytes(&bytes, mib);
    var buffer: [1024]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try validation.writeIssues(&w, &report);
    const out = w.buffered();
    try testing.expect(std.mem.indexOf(u8, out, "flag de boot inesperada 0x01") != null);
    try testing.expect(std.mem.indexOf(u8, out, "setor 0") != null);
}
