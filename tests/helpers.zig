const std = @import("std");

pub fn emptyMbr(disk_id: u32) [512]u8 {
    var bytes = [_]u8{0} ** 512;
    std.mem.writeInt(u32, bytes[440..444], disk_id, .little);
    bytes[510] = 0x55;
    bytes[511] = 0xAA;
    return bytes;
}

pub fn setEntry(bytes: *[512]u8, index: usize, boot: u8, type_code: u8, lba: u32, sectors: u32) void {
    const e = bytes[446 + index * 16 ..][0..16];
    e[0] = boot;
    e[1] = 0xFE;
    e[2] = 0xFF;
    e[3] = 0xFF;
    e[4] = type_code;
    e[5] = 0xFE;
    e[6] = 0xFF;
    e[7] = 0xFF;
    std.mem.writeInt(u32, e[8..12], lba, .little);
    std.mem.writeInt(u32, e[12..16], sectors, .little);
}
