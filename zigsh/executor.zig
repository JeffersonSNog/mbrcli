const std = @import("std");
const builtin = @import("builtin");
const parser = @import("parser.zig");

const StdIo = std.process.SpawnOptions.StdIo;

pub const Jobs = struct {
    ids: std.ArrayList(std.process.Child.Id) = .empty,

    pub fn deinit(self: *Jobs, gpa: std.mem.Allocator) void {
        self.ids.deinit(gpa);
    }

    pub fn reap(self: *Jobs, out: *std.Io.Writer) !void {
        if (builtin.os.tag == .linux) {
            var i: usize = 0;
            while (i < self.ids.items.len) {
                const pid = self.ids.items[i];
                var status: u32 = 0;
                const rc = std.os.linux.waitpid(pid, &status, std.os.linux.W.NOHANG);
                if (rc == 0) {
                    i += 1;
                    continue;
                }
                if (rc == @as(usize, @intCast(pid))) try out.print("[{d}] concluído\n", .{pid});
                _ = self.ids.swapRemove(i);
            }
        }
    }
};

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

pub fn run(
    io: std.Io,
    gpa: std.mem.Allocator,
    allocator: std.mem.Allocator,
    pipeline: parser.Pipeline,
    jobs: *Jobs,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !void {
    var children: std.ArrayList(std.process.Child) = .empty;
    var previous: ?std.Io.File = null;
    defer if (previous) |f| f.close(io);

    for (pipeline.commands, 0..) |cmd, i| {
        const last = i + 1 == pipeline.commands.len;
        var redirects = (try Redirects.open(io, cmd, err)) orelse break;
        defer redirects.close(io);

        const stdin: StdIo = if (redirects.stdin) |f| .{ .file = f } else if (previous) |f| .{ .file = f } else .inherit;
        const stdout: StdIo = if (redirects.stdout) |f| .{ .file = f } else if (last) .inherit else .pipe;
        const stderr: StdIo = if (redirects.stderr) |f| .{ .file = f } else .inherit;

        var child = std.process.spawn(io, .{
            .argv = cmd.args,
            .stdin = stdin,
            .stdout = stdout,
            .stderr = stderr,
        }) catch |e| {
            try err.print("zigsh: {s}: {s}\n", .{ cmd.args[0], describeSpawn(e) });
            break;
        };
        if (previous) |f| {
            f.close(io);
            previous = null;
        }
        if (child.stdout) |pipe| {
            previous = pipe;
            child.stdout = null;
        }
        try children.append(allocator, child);
    }

    if (pipeline.background) {
        for (children.items) |child| try jobs.ids.append(gpa, child.id.?);
        if (builtin.os.tag == .linux and children.items.len > 0) {
            const pid = children.items[children.items.len - 1].id.?;
            try out.print("[Processo disparado em segundo plano] pid {d}\n", .{pid});
        } else {
            try out.writeAll("[Processo disparado em segundo plano]\n");
        }
        return;
    }
    for (children.items) |*child| _ = try child.wait(io);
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
