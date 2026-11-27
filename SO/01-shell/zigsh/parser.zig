const std = @import("std");

pub const Command = struct {
    args: []const []const u8,
    stdin_file: ?[]const u8 = null,
    stdout_file: ?[]const u8 = null,
    stderr_file: ?[]const u8 = null,
};

pub const Pipeline = struct {
    commands: []const Command,
    background: bool = false,
};

pub const ParseError = error{
    MissingFile,
    EmptyCommand,
    MisplacedAmpersand,
    UnclosedQuote,
} || std.mem.Allocator.Error;

const Token = struct {
    text: []const u8,
    quoted: bool,
};

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t';
}

fn tokenize(allocator: std.mem.Allocator, line: []const u8) ParseError![]Token {
    var tokens: std.ArrayList(Token) = .empty;
    var i: usize = 0;
    while (i < line.len) {
        if (isSpace(line[i])) {
            i += 1;
            continue;
        }
        var text: std.ArrayList(u8) = .empty;
        var quoted = false;
        while (i < line.len and !isSpace(line[i])) {
            const c = line[i];
            if (c == '"' or c == '\'') {
                const end = std.mem.indexOfScalarPos(u8, line, i + 1, c) orelse return error.UnclosedQuote;
                try text.appendSlice(allocator, line[i + 1 .. end]);
                quoted = true;
                i = end + 1;
            } else {
                try text.append(allocator, c);
                i += 1;
            }
        }
        try tokens.append(allocator, .{ .text = try text.toOwnedSlice(allocator), .quoted = quoted });
    }
    return tokens.toOwnedSlice(allocator);
}

fn isOperator(token: Token) bool {
    if (token.quoted) return false;
    const operators = [_][]const u8{ "|", "&", ">", "2>", "<" };
    for (operators) |op| {
        if (std.mem.eql(u8, token.text, op)) return true;
    }
    return false;
}

pub fn parse(allocator: std.mem.Allocator, line: []const u8) ParseError!Pipeline {
    const tokens = try tokenize(allocator, line);
    var commands: std.ArrayList(Command) = .empty;
    var args: std.ArrayList([]const u8) = .empty;
    var current: Command = .{ .args = &.{} };
    var has_redirect = false;
    var background = false;

    var i: usize = 0;
    while (i < tokens.len) : (i += 1) {
        const token = tokens[i];
        if (background) return error.MisplacedAmpersand;
        if (!isOperator(token)) {
            try args.append(allocator, token.text);
            continue;
        }
        if (std.mem.eql(u8, token.text, "|")) {
            if (args.items.len == 0) return error.EmptyCommand;
            current.args = try args.toOwnedSlice(allocator);
            try commands.append(allocator, current);
            current = .{ .args = &.{} };
            has_redirect = false;
        } else if (std.mem.eql(u8, token.text, "&")) {
            background = true;
        } else {
            if (i + 1 >= tokens.len or isOperator(tokens[i + 1])) return error.MissingFile;
            i += 1;
            const file = tokens[i].text;
            if (std.mem.eql(u8, token.text, ">")) {
                current.stdout_file = file;
            } else if (std.mem.eql(u8, token.text, "2>")) {
                current.stderr_file = file;
            } else {
                current.stdin_file = file;
            }
            has_redirect = true;
        }
    }

    if (args.items.len == 0) {
        if (commands.items.len == 0 and !background and !has_redirect) return .{ .commands = &.{} };
        return error.EmptyCommand;
    }
    current.args = try args.toOwnedSlice(allocator);
    try commands.append(allocator, current);
    return .{ .commands = try commands.toOwnedSlice(allocator), .background = background };
}

pub fn message(err: ParseError) []const u8 {
    return switch (err) {
        error.MissingFile => "falta o nome do arquivo após o redirecionamento",
        error.EmptyCommand => "comando vazio antes ou depois de um operador",
        error.MisplacedAmpersand => "o operador & só pode aparecer no final do comando",
        error.UnclosedQuote => "aspas sem fechamento",
        error.OutOfMemory => "memória insuficiente",
    };
}
