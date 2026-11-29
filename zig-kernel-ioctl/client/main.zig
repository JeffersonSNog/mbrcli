const std = @import("std");
const abi = @import("abi");
const linux = std.os.linux;

const Request = abi.Request;

const Nome = struct {
    nome: []const u8,
    nr: u8,
};

const nomes = [_]Nome{
    .{ .nome = "soma", .nr = @intFromEnum(abi.Operacao.soma) },
    .{ .nome = "sub", .nr = @intFromEnum(abi.Operacao.sub) },
    .{ .nome = "mult", .nr = @intFromEnum(abi.Operacao.mult) },
    .{ .nome = "div", .nr = @intFromEnum(abi.Operacao.div) },
};

const uso =
    \\Uso: zigcalc <soma|sub|mult|div> <a> <b>
    \\     zigcalc --comando <numero> <a> <b>
    \\     zigcalc --ponteiro-invalido <soma|sub|mult|div> <a> <b>
    \\
;

const dispositivo = "/dev/zigcalc";

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var out_buffer: [256]u8 = undefined;
    var out_writer = std.Io.File.stdout().writerStreaming(io, &out_buffer);
    const out = &out_writer.interface;
    var err_buffer: [256]u8 = undefined;
    var err_writer = std.Io.File.stderr().writerStreaming(io, &err_buffer);
    const err = &err_writer.interface;

    const codigo = executar(args, out, err) catch |e| switch (e) {
        error.Uso => blk: {
            try err.writeAll(uso);
            break :blk 2;
        },
        else => return e,
    };
    try out.flush();
    try err.flush();
    std.process.exit(codigo);
}

fn executar(args: []const [:0]const u8, out: *std.Io.Writer, err: *std.Io.Writer) !u8 {
    var resto = if (args.len > 0) args[1..] else args;
    var ponteiro_invalido = false;

    if (resto.len > 0 and std.mem.eql(u8, resto[0], "--ponteiro-invalido")) {
        ponteiro_invalido = true;
        resto = resto[1..];
    }
    if (resto.len == 4 and std.mem.eql(u8, resto[0], "--comando")) {
        const nr = std.fmt.parseInt(u8, resto[1], 10) catch return error.Uso;
        return enviar(nr, resto[2], resto[3], ponteiro_invalido, out, err);
    }
    if (resto.len != 3) return error.Uso;

    for (nomes) |n| {
        if (std.mem.eql(u8, resto[0], n.nome)) return enviar(n.nr, resto[1], resto[2], ponteiro_invalido, out, err);
    }
    try err.print("Erro: operação desconhecida: {s}\n", .{resto[0]});
    return error.Uso;
}

fn enviar(nr: u8, texto_a: []const u8, texto_b: []const u8, ponteiro_invalido: bool, out: *std.Io.Writer, err: *std.Io.Writer) !u8 {
    const a = std.fmt.parseInt(i32, texto_a, 10) catch {
        try err.print("Erro: operando inválido: {s}\n", .{texto_a});
        return 2;
    };
    const b = std.fmt.parseInt(i32, texto_b, 10) catch {
        try err.print("Erro: operando inválido: {s}\n", .{texto_b});
        return 2;
    };

    const fd_ret = linux.openat(linux.AT.FDCWD, dispositivo, .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0);
    switch (linux.errno(fd_ret)) {
        .SUCCESS => {},
        .NOENT => {
            try err.print("Erro: {s} não existe (o módulo está carregado?)\n", .{dispositivo});
            return 1;
        },
        .ACCES, .PERM => {
            try err.print("Erro: sem permissão para abrir {s}\n", .{dispositivo});
            return 1;
        },
        else => |e| {
            try err.print("Erro: não foi possível abrir {s} ({s})\n", .{ dispositivo, @tagName(e) });
            return 1;
        },
    }
    const fd: linux.fd_t = @intCast(fd_ret);
    defer _ = linux.close(fd);

    var req: Request = .{ .a = a, .b = b, .resultado = 0 };
    const cmd = linux.IOCTL.IOWR(abi.magic, nr, Request);
    const endereco: usize = if (ponteiro_invalido) 0 else @intFromPtr(&req);
    const rc = linux.ioctl(fd, cmd, endereco);

    switch (linux.errno(rc)) {
        .SUCCESS => {
            try out.print("Resultado: {d}\n", .{req.resultado});
            return 0;
        },
        .DOM => try err.writeAll("Erro: divisão por zero\n"),
        .RANGE => try err.writeAll("Erro: transbordamento aritmético\n"),
        .NOTTY => try err.writeAll("Erro: comando desconhecido\n"),
        .FAULT => try err.writeAll("Erro: endereço inválido\n"),
        .INVAL => try err.writeAll("Erro: dados inválidos\n"),
        else => |e| try err.print("Erro: ioctl falhou ({s})\n", .{@tagName(e)}),
    }
    return 1;
}
