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
        const linha = try entrada.takeDelimiter('\n') orelse break;
        const comando = std.mem.trimEnd(u8, linha, "\r");
        if (std.mem.eql(u8, comando, "sair")) {
            break;
        }
        try saida.print("comando: {s}\n", .{comando});
    }
    try saida.flush();
}
