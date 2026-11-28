const std = @import("std");
const parser = @import("zigsh_parser");

const testing = std.testing;

fn parse(arena: *std.heap.ArenaAllocator, line: []const u8) !parser.Pipeline {
    return parser.parse(arena.allocator(), line);
}

test "linha vazia não gera comandos" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqual(@as(usize, 0), (try parse(&arena, "")).commands.len);
    try testing.expectEqual(@as(usize, 0), (try parse(&arena, "   \t ")).commands.len);
}

test "separa argumentos por espaço" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const p = try parse(&arena, "  /bin/ls   -la  /tmp ");
    try testing.expectEqual(@as(usize, 1), p.commands.len);
    const args = p.commands[0].args;
    try testing.expectEqual(@as(usize, 3), args.len);
    try testing.expectEqualStrings("/bin/ls", args[0]);
    try testing.expectEqualStrings("-la", args[1]);
    try testing.expectEqualStrings("/tmp", args[2]);
    try testing.expect(!p.background);
}

test "aspas mantêm espaços e são removidas" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const p = try parse(&arena, "/bin/echo \"Teste de criacao\" 'outro texto'");
    const args = p.commands[0].args;
    try testing.expectEqual(@as(usize, 3), args.len);
    try testing.expectEqualStrings("Teste de criacao", args[1]);
    try testing.expectEqualStrings("outro texto", args[2]);
}

test "redirecionamentos de saída, erro e entrada" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const p = try parse(&arena, "/bin/sort < entrada.txt > saida.txt 2> erros.log");
    const cmd = p.commands[0];
    try testing.expectEqual(@as(usize, 1), cmd.args.len);
    try testing.expectEqualStrings("entrada.txt", cmd.stdin_file.?);
    try testing.expectEqualStrings("saida.txt", cmd.stdout_file.?);
    try testing.expectEqualStrings("erros.log", cmd.stderr_file.?);
}

test "segundo plano com & no final" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const p = try parse(&arena, "/bin/sleep 5 &");
    try testing.expect(p.background);
    try testing.expectEqual(@as(usize, 2), p.commands[0].args.len);
}

test "pipeline com dois comandos" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const p = try parse(&arena, "/bin/cat arquivo.txt | /bin/grep termo");
    try testing.expectEqual(@as(usize, 2), p.commands.len);
    try testing.expectEqualStrings("/bin/cat", p.commands[0].args[0]);
    try testing.expectEqualStrings("termo", p.commands[1].args[1]);
}

test "operador entre aspas é argumento comum" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const p = try parse(&arena, "/bin/echo \">\" \"|\" \"&\"");
    try testing.expectEqual(@as(usize, 4), p.commands[0].args.len);
    try testing.expectEqual(@as(?[]const u8, null), p.commands[0].stdout_file);
    try testing.expect(!p.background);
}

test "erros de sintaxe" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expectError(error.MissingFile, parse(&arena, "/bin/ls >"));
    try testing.expectError(error.MissingFile, parse(&arena, "/bin/ls > | /bin/wc"));
    try testing.expectError(error.EmptyCommand, parse(&arena, "> saida.txt"));
    try testing.expectError(error.EmptyCommand, parse(&arena, "| /bin/wc"));
    try testing.expectError(error.EmptyCommand, parse(&arena, "/bin/ls |"));
    try testing.expectError(error.EmptyCommand, parse(&arena, "&"));
    try testing.expectError(error.MisplacedAmpersand, parse(&arena, "/bin/sleep 1 & /bin/ls"));
    try testing.expectError(error.UnclosedQuote, parse(&arena, "/bin/echo \"sem fim"));
}
