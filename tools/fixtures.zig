const std = @import("std");

const Part = struct { boot: u8, type_code: u8, lba: u32, sectors: u32 };

const Fixture = struct {
    name: []const u8,
    size: usize,
    disk_id: u32,
    signature: [2]u8 = .{ 0x55, 0xAA },
    parts: []const Part = &.{},
};

const mib = 1048576;

const fixtures = [_]Fixture{
    .{ .name = "valid-empty.img", .size = mib, .disk_id = 0x0BADCAFE },
    .{ .name = "valid-mbr.img", .size = 4 * mib, .disk_id = 0xA1B2C3D4, .parts = &.{
        .{ .boot = 0x80, .type_code = 0x83, .lba = 2048, .sectors = 2048 },
        .{ .boot = 0x00, .type_code = 0x07, .lba = 4096, .sectors = 2048 },
    } },
    .{ .name = "four-partitions.img", .size = 4 * mib, .disk_id = 0x11223344, .parts = &.{
        .{ .boot = 0x80, .type_code = 0x0C, .lba = 2048, .sectors = 1024 },
        .{ .boot = 0x00, .type_code = 0x82, .lba = 3072, .sectors = 1024 },
        .{ .boot = 0x00, .type_code = 0x0F, .lba = 4096, .sectors = 2048 },
        .{ .boot = 0x00, .type_code = 0x42, .lba = 6144, .sectors = 2048 },
    } },
    .{ .name = "gpt-protective.img", .size = mib, .disk_id = 0, .parts = &.{
        .{ .boot = 0x00, .type_code = 0xEE, .lba = 1, .sectors = 2047 },
    } },
    .{ .name = "invalid-signature.img", .size = mib, .disk_id = 0xDEADBEEF, .signature = .{ 0x00, 0x00 } },
    .{ .name = "overlapping.img", .size = 4 * mib, .disk_id = 0x0000BEEF, .parts = &.{
        .{ .boot = 0x80, .type_code = 0x83, .lba = 2048, .sectors = 4096 },
        .{ .boot = 0x00, .type_code = 0x83, .lba = 4096, .sectors = 2048 },
    } },
    .{ .name = "beyond-end.img", .size = 2 * mib, .disk_id = 0x00C0FFEE, .parts = &.{
        .{ .boot = 0x00, .type_code = 0x83, .lba = 2048, .sectors = 8192 },
    } },
    .{ .name = "malformed.img", .size = mib, .disk_id = 0x12345678, .parts = &.{
        .{ .boot = 0x7F, .type_code = 0x83, .lba = 0, .sectors = 100 },
        .{ .boot = 0x00, .type_code = 0x07, .lba = 500, .sectors = 0 },
    } },
};

fn build(allocator: std.mem.Allocator, f: Fixture) ![]u8 {
    const data = try allocator.alloc(u8, f.size);
    @memset(data, 0);
    std.mem.writeInt(u32, data[440..444], f.disk_id, .little);
    for (f.parts, 0..) |p, i| {
        const e = data[446 + i * 16 ..][0..16];
        e[0] = p.boot;
        e[1] = 0xFE;
        e[2] = 0xFF;
        e[3] = 0xFF;
        e[4] = p.type_code;
        e[5] = 0xFE;
        e[6] = 0xFF;
        e[7] = 0xFF;
        std.mem.writeInt(u32, e[8..12], p.lba, .little);
        std.mem.writeInt(u32, e[12..16], p.sectors, .little);
    }
    data[510] = f.signature[0];
    data[511] = f.signature[1];
    return data;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const allocator = init.arena.allocator();
    const cwd = std.Io.Dir.cwd();
    var dir = try cwd.createDirPathOpen(io, "fixtures", .{});
    defer dir.close(io);
    for (fixtures) |f| {
        try dir.writeFile(io, .{ .sub_path = f.name, .data = try build(allocator, f) });
    }
    try dir.writeFile(io, .{ .sub_path = "truncated.img", .data = &([_]u8{0} ** 100) });
}
