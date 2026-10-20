const std = @import("std");
const mbr = @import("mbr");
const partition = @import("partition");
const validation = @import("validation");

const usage = "Uso: mbrcli caminho/para/disco.img\n";

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var out_buffer: [4096]u8 = undefined;
    var out_writer: std.Io.File.Writer = .initStreaming(.stdout(), io, &out_buffer);
    const out = &out_writer.interface;

    var err_buffer: [1024]u8 = undefined;
    var err_writer: std.Io.File.Writer = .initStreaming(.stderr(), io, &err_buffer);
    const err = &err_writer.interface;

    if (args.len == 2 and (std.mem.eql(u8, args[1], "-h") or std.mem.eql(u8, args[1], "--help"))) {
        try out.writeAll(usage);
        try out.flush();
        return;
    }

    if (args.len != 2 or args[1].len == 0 or args[1][0] == '-') {
        try err.writeAll("Erro: argumentos inválidos.\n" ++ usage);
        try err.flush();
        std.process.exit(2);
    }

    const path = args[1];
    const image = mbr.load(io, path) catch |e| {
        try err.print("Erro: {s}: {s}\n", .{ path, mbr.errorMessage(e) });
        try err.flush();
        std.process.exit(1);
    };

    try mbr.writeHeader(out, path, &image);

    if (!image.mbr.hasValidSignature()) {
        try out.writeAll("\nErro: assinatura MBR ausente ou incorreta; a tabela de partições não foi interpretada.\n");
        try out.flush();
        std.process.exit(1);
    }

    const entries = partition.decode(&image.mbr);
    try partition.writePartitions(out, &entries);

    const report = validation.check(&entries, image.size);
    try validation.writeIssues(out, &report);
    try out.flush();

    if (report.len > 0) std.process.exit(3);
}
