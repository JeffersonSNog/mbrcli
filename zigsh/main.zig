const std = @import("std");
const builtins = @import("builtins.zig");
const parser = @import("parser.zig");
const executor = @import("executor.zig");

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

    var jobs: executor.Jobs = .{};
    defer jobs.deinit(init.gpa);

    while (true) {
        _ = arena.reset(.retain_capacity);
        try jobs.reap(out);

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

        const pipeline = parser.parse(arena.allocator(), line) catch |e| {
            try err.print("zigsh: {s}\n", .{parser.message(e)});
            try err.flush();
            continue;
        };
        if (pipeline.commands.len == 0) continue;

        const first = pipeline.commands[0];
        if (pipeline.commands.len == 1 and builtins.isBuiltin(first.args[0])) {
            try builtins.run(io, init.environ_map, first.args, out, err);
        } else {
            try executor.run(io, init.gpa, arena.allocator(), pipeline, &jobs, out, err);
        }
        try out.flush();
        try err.flush();
    }
    try out.flush();
}
