const std = @import("std");
const mbr = @import("mbr");
const partition = @import("partition");

const Entry = partition.Entry;

pub const Issue = union(enum) {
    unexpected_boot_flag: struct { number: u8, flag: u8 },
    zero_sectors: u8,
    includes_sector_zero: u8,
    beyond_image: struct { number: u8, end_byte: u64, image_size: u64 },
    overlap: struct { first: u8, second: u8 },
};

pub const Report = struct {
    items: [32]Issue = undefined,
    len: usize = 0,

    fn add(self: *Report, issue: Issue) void {
        self.items[self.len] = issue;
        self.len += 1;
    }

    pub fn slice(self: *const Report) []const Issue {
        return self.items[0..self.len];
    }

    pub fn count(self: *const Report, tag: std.meta.Tag(Issue)) usize {
        var n: usize = 0;
        for (self.slice()) |issue| {
            if (issue == tag) n += 1;
        }
        return n;
    }
};

fn overlaps(a: Entry, b: Entry) bool {
    const a_end = a.endLba() orelse return false;
    const b_end = b.endLba() orelse return false;
    return a.lba_start <= b_end and b.lba_start <= a_end;
}

pub fn check(entries: *const [mbr.entry_count]Entry, image_size: u64) Report {
    var report: Report = .{};
    for (entries) |e| {
        if (e.kind == .empty) continue;
        if (e.boot_flag != 0x00 and e.boot_flag != 0x80) {
            report.add(.{ .unexpected_boot_flag = .{ .number = e.number, .flag = e.boot_flag } });
        }
        if (e.sectors == 0) {
            report.add(.{ .zero_sectors = e.number });
            continue;
        }
        if (e.lba_start == 0) {
            report.add(.{ .includes_sector_zero = e.number });
        }
        if (e.endByte() > image_size) {
            report.add(.{ .beyond_image = .{ .number = e.number, .end_byte = e.endByte(), .image_size = image_size } });
        }
    }
    for (entries, 0..) |a, i| {
        if (a.kind != .data) continue;
        for (entries[i + 1 ..]) |b| {
            if (b.kind != .data) continue;
            if (overlaps(a, b)) report.add(.{ .overlap = .{ .first = a.number, .second = b.number } });
        }
    }
    return report;
}

pub fn writeIssues(w: *std.Io.Writer, report: *const Report) !void {
    try w.writeAll("\nDiagnósticos\n");
    if (report.len == 0) {
        try w.writeAll("  Nenhuma inconsistência encontrada.\n");
        return;
    }
    for (report.slice()) |issue| {
        switch (issue) {
            .unexpected_boot_flag => |d| try w.print("  [aviso] Partição {d}: flag de boot inesperada 0x{X:0>2} (esperado 0x00 ou 0x80)\n", .{ d.number, d.flag }),
            .zero_sectors => |n| try w.print("  [aviso] Partição {d}: entrada preenchida com número de setores igual a zero\n", .{n}),
            .includes_sector_zero => |n| try w.print("  [erro] Partição {d}: intervalo LBA inclui o setor 0 (MBR)\n", .{n}),
            .beyond_image => |d| try w.print("  [erro] Partição {d}: termina no byte {d}, além do fim da imagem ({d} bytes)\n", .{ d.number, d.end_byte, d.image_size }),
            .overlap => |d| try w.print("  [erro] Partições {d} e {d}: intervalos LBA sobrepostos\n", .{ d.first, d.second }),
        }
    }
}
