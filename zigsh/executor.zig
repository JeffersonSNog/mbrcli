const std = @import("std");
const parser = @import("parser.zig");

const Redirects = struct {
    stdin: ?std.Io.File = null,
    stdout: ?std.Io.File = null,
    stderr: ?std.Io.File = null,

    fn open(io: std.Io, cmd: parser.Command, err: *std.Io.Writer) !?Redirects {
        const cwd = std.Io.Dir.cwd();
        var r: Redirects = .{};
        if (cmd.stdin_file) |path| {
            r.stdin = cwd.openFile(io, path, .{}) catch |e| return r.fail(io, err, path, e);
        }
        if (cmd.stdout_file) |path| {
            r.stdout = cwd.createFile(io, path, .{}) catch |e| return r.fail(io, err, path, e);
        }
        if (cmd.stderr_file) |path| {
            r.stderr = cwd.createFile(io, path, .{}) catch |e| return r.fail(io, err, path, e);
        }
        return r;
    }

    fn fail(self: *Redirects, io: std.Io, err: *std.Io.Writer, path: []const u8, e: anyerror) !?Redirects {
        self.close(io);
        try err.print("zigsh: {s}: {s}\n", .{ path, describe(e) });
        return null;
    }

    fn close(self: *Redirects, io: std.Io) void {
        if (self.stdin) |f| f.close(io);
        if (self.stdout) |f| f.close(io);
        if (self.stderr) |f| f.close(io);
        self.* = .{};
    }
};

pub fn run(io: std.Io, pipeline: parser.Pipeline, err: *std.Io.Writer) !void {
    if (pipeline.commands.len > 1 or pipeline.background) {
        try err.writeAll("zigsh: pipeline e segundo plano ainda não são suportados\n");
        return;
    }
    const cmd = pipeline.commands[0];
    var redirects = (try Redirects.open(io, cmd, err)) orelse return;
    defer redirects.close(io);

    var child = std.process.spawn(io, .{
        .argv = cmd.args,
        .stdin = if (redirects.stdin) |f| .{ .file = f } else .inherit,
        .stdout = if (redirects.stdout) |f| .{ .file = f } else .inherit,
        .stderr = if (redirects.stderr) |f| .{ .file = f } else .inherit,
    }) catch |e| {
        try err.print("zigsh: {s}: {s}\n", .{ cmd.args[0], describeSpawn(e) });
        return;
    };
    _ = try child.wait(io);
}

fn describe(e: anyerror) []const u8 {
    return switch (e) {
        error.FileNotFound => "arquivo ou diretório não encontrado",
        error.AccessDenied, error.PermissionDenied => "permissão negada",
        error.IsDir => "é um diretório",
        error.NotDir => "caminho inválido",
        else => @errorName(e),
    };
}

fn describeSpawn(e: anyerror) []const u8 {
    return switch (e) {
        error.FileNotFound => "comando não encontrado",
        error.AccessDenied, error.PermissionDenied => "permissão negada",
        else => @errorName(e),
    };
}
