const std = @import("std");

pub fn main(init: std.process.Init) !void {
    var buf_entrada: [1024]u8 = undefined;
    var leitor = std.Io.File.stdin().readerStreaming(init.io, &buf_entrada);
    const entrada = &leitor.interface;
    var buf_saida: [1024]u8 = undefined;
    var escritor = std.Io.File.stdout().writerStreaming(init.io, &buf_saida);
    const saida = &escritor.interface;
    while (true) {
        try saida.print("> ", .{});
        try saida.flush();
        const linha = entrada.takeDelimiter('\n') catch |err| switch (err) {
            error.StreamTooLong => {
                _ = entrada.discardDelimiterInclusive('\n') catch break;
                try saida.print("erro: linha maior que {d} bytes\n", .{buf_entrada.len});
                continue;
            },
            else => |e| return e,
        } orelse break;
        const comando = std.mem.trimEnd(u8, linha, "\r");
        if (std.mem.eql(u8, comando, "sair")) {
            break;
        }
        var filho = std.process.spawn(init.io, .{
            .argv = &.{ "sh", "-c", comando },
        }) catch |err| {
            try saida.print("erro: não foi possível executar ({s})\n", .{@errorName(err)});
            continue;
        };
        const status = try filho.wait(init.io);
        try saida.print("status: {any}\n", .{status});
    }
    try saida.flush();
}
