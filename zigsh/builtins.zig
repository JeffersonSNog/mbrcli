const std = @import("std");

const names = [_][]const u8{ "cd", "pwd", "help", "exit" };

pub fn isBuiltin(name: []const u8) bool {
    for (names) |n| {
        if (std.mem.eql(u8, name, n)) return true;
    }
    return false;
}

pub fn run(
    io: std.Io,
    environ: *const std.process.Environ.Map,
    args: []const []const u8,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !void {
    const name = args[0];
    if (std.mem.eql(u8, name, "cd")) {
        const target = if (args.len > 1) args[1] else environ.get("HOME") orelse {
            try err.writeAll("zigsh: cd: HOME não definido\n");
            return;
        };
        std.process.setCurrentPath(io, target) catch |e| {
            try err.print("zigsh: cd: {s}: {s}\n", .{ target, describe(e) });
        };
    } else if (std.mem.eql(u8, name, "pwd")) {
        var buffer: [4096]u8 = undefined;
        const len = std.process.currentPath(io, &buffer) catch |e| {
            try err.print("zigsh: pwd: {s}\n", .{describe(e)});
            return;
        };
        try out.print("{s}\n", .{buffer[0..len]});
    } else if (std.mem.eql(u8, name, "help")) {
        try out.writeAll(
            \\zigsh - shell minimalista
            \\
            \\Comandos internos:
            \\  cd [diretório]   muda o diretório atual (sem argumento, vai para HOME)
            \\  pwd              mostra o diretório atual
            \\  help             mostra esta ajuda
            \\  exit [código]    encerra o shell com o código informado (padrão 0)
            \\
            \\Outros comandos são executados como processos filhos.
            \\  cmd > arquivo    redireciona a saída padrão
            \\  cmd 2> arquivo   redireciona a saída de erros
            \\  cmd < arquivo    lê a entrada padrão do arquivo
            \\  cmd1 | cmd2      liga a saída de cmd1 à entrada de cmd2
            \\  cmd &            executa em segundo plano
            \\
        );
    } else if (std.mem.eql(u8, name, "exit")) {
        const code: u8 = if (args.len > 1) std.fmt.parseInt(u8, args[1], 10) catch {
            try err.print("zigsh: exit: código inválido: {s}\n", .{args[1]});
            return;
        } else 0;
        try out.flush();
        try err.flush();
        std.process.exit(code);
    }
}

fn describe(e: anyerror) []const u8 {
    return switch (e) {
        error.FileNotFound => "arquivo ou diretório não encontrado",
        error.NotDir => "não é um diretório",
        error.AccessDenied, error.PermissionDenied => "permissão negada",
        error.NameTooLong => "caminho muito longo",
        else => @errorName(e),
    };
}
