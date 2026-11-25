const std = @import("std");
const builtins = @import("builtins.zig");

pub fn main(init: std.process.Init) !void {
    const io = init.io;

    var in_buffer: [4096]u8 = undefined;
    var in_reader = std.Io.File.stdin().readerStreaming(io, &in_buffer);
    const in = &in_reader.interface;

    var out_buffer: [4096]u8 = undefined;
    var out_writer = std.Io.File.stdout().writerStreaming(io, &out_buffer);
    const out = &out_writer.interface;

    var err_buffer: [1024]u8 = undefined;
    var err_writer = std.Io.File.stderr().writerStreaming(io, &err_buffer);
    const err = &err_writer.interface;

    var arena: std.heap.ArenaAllocator = .init(init.gpa);
    defer arena.deinit();

    while (true) {
        _ = arena.reset(.retain_capacity);
        const allocator = arena.allocator();

        var cwd_buffer: [4096]u8 = undefined;
        const cwd_len = std.process.currentPath(io, &cwd_buffer) catch 0;
        try out.print("zigsh [{s}]> ", .{cwd_buffer[0..cwd_len]});
        try out.flush();

        const raw = in.takeDelimiter('\n') catch |e| switch (e) {
            error.StreamTooLong => {
                _ = in.discardDelimiterInclusive('\n') catch break;
                try err.print("zigsh: linha maior que {d} bytes\n", .{in_buffer.len});
                try err.flush();
                continue;
            },
            else => |other| return other,
        } orelse {
            try out.writeAll("\n");
            break;
        };
        const line = std.mem.trimEnd(u8, raw, "\r");

        var args: std.ArrayList([]const u8) = .empty;
        var it = std.mem.tokenizeScalar(u8, line, ' ');
        while (it.next()) |arg| try args.append(allocator, arg);
        if (args.items.len == 0) continue;

        if (builtins.isBuiltin(args.items[0])) {
            try builtins.run(io, init.environ_map, args.items, out, err);
        } else {
            try err.print("zigsh: {s}: comandos externos ainda não são suportados\n", .{args.items[0]});
        }
        try out.flush();
        try err.flush();
    }
    try out.flush();
}
