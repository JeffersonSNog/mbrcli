const abi = @import("zigcalc_abi.zig");

const Request = abi.Request;
const Operacao = abi.Operacao;

const EINVAL: c_int = 22;
const ENOTTY: c_int = 25;
const EDOM: c_int = 33;
const ERANGE: c_int = 34;

pub const ErroCalculo = error{ DivisaoPorZero, Transbordamento };

pub fn soma(a: i32, b: i32) ErroCalculo!i32 {
    const r = @addWithOverflow(a, b);
    if (r[1] != 0) return error.Transbordamento;
    return r[0];
}

pub fn sub(a: i32, b: i32) ErroCalculo!i32 {
    const r = @subWithOverflow(a, b);
    if (r[1] != 0) return error.Transbordamento;
    return r[0];
}

pub fn mult(a: i32, b: i32) ErroCalculo!i32 {
    const r = @mulWithOverflow(a, b);
    if (r[1] != 0) return error.Transbordamento;
    return r[0];
}

pub fn div(a: i32, b: i32) ErroCalculo!i32 {
    if (b == 0) return error.DivisaoPorZero;
    if (a == -2147483648 and b == -1) return error.Transbordamento;
    return @divTrunc(a, b);
}

fn codigo(err: ErroCalculo) c_int {
    return switch (err) {
        error.DivisaoPorZero => -EDOM,
        error.Transbordamento => -ERANGE,
    };
}

fn exportar(resultado: ErroCalculo!i32, saida: ?*i32) c_int {
    const destino = saida orelse return -EINVAL;
    destino.* = resultado catch |err| return codigo(err);
    return 0;
}

pub export fn zig_soma(a: i32, b: i32, resultado: ?*i32) c_int {
    return exportar(soma(a, b), resultado);
}

pub export fn zig_sub(a: i32, b: i32, resultado: ?*i32) c_int {
    return exportar(sub(a, b), resultado);
}

pub export fn zig_mult(a: i32, b: i32, resultado: ?*i32) c_int {
    return exportar(mult(a, b), resultado);
}

pub export fn zig_div(a: i32, b: i32, resultado: ?*i32) c_int {
    return exportar(div(a, b), resultado);
}

pub export fn zigcalc_executar(nr: u32, req: ?*Request) c_int {
    const r = req orelse return -EINVAL;
    if (nr == @intFromEnum(Operacao.soma)) return zig_soma(r.a, r.b, &r.resultado);
    if (nr == @intFromEnum(Operacao.sub)) return zig_sub(r.a, r.b, &r.resultado);
    if (nr == @intFromEnum(Operacao.mult)) return zig_mult(r.a, r.b, &r.resultado);
    if (nr == @intFromEnum(Operacao.div)) return zig_div(r.a, r.b, &r.resultado);
    return -ENOTTY;
}

const std = @import("std");
const testing = std.testing;

const max: i32 = std.math.maxInt(i32);
const min: i32 = std.math.minInt(i32);

test "soma" {
    try testing.expectEqual(@as(i32, 30), try soma(10, 20));
    try testing.expectEqual(@as(i32, -5), try soma(-10, 5));
    try testing.expectEqual(max, try soma(max - 1, 1));
    try testing.expectError(error.Transbordamento, soma(max, 1));
    try testing.expectError(error.Transbordamento, soma(min, -1));
}

test "subtração" {
    try testing.expectEqual(@as(i32, 35), try sub(50, 15));
    try testing.expectEqual(@as(i32, -35), try sub(15, 50));
    try testing.expectError(error.Transbordamento, sub(min, 1));
    try testing.expectError(error.Transbordamento, sub(max, -1));
}

test "multiplicação" {
    try testing.expectEqual(@as(i32, 56), try mult(7, 8));
    try testing.expectEqual(@as(i32, -56), try mult(-7, 8));
    try testing.expectEqual(@as(i32, 0), try mult(0, max));
    try testing.expectError(error.Transbordamento, mult(65536, 65536));
    try testing.expectError(error.Transbordamento, mult(min, -1));
}

test "divisão" {
    try testing.expectEqual(@as(i32, 25), try div(100, 4));
    try testing.expectEqual(@as(i32, -3), try div(-7, 2));
    try testing.expectEqual(@as(i32, 3), try div(7, 2));
    try testing.expectEqual(min, try div(min, 1));
    try testing.expectError(error.DivisaoPorZero, div(10, 0));
    try testing.expectError(error.Transbordamento, div(min, -1));
}

test "funções exportadas devolvem códigos de erro do kernel" {
    var r: i32 = 0;
    try testing.expectEqual(@as(c_int, 0), zig_soma(10, 20, &r));
    try testing.expectEqual(@as(i32, 30), r);
    try testing.expectEqual(@as(c_int, -EDOM), zig_div(1, 0, &r));
    try testing.expectEqual(@as(c_int, -ERANGE), zig_mult(max, 2, &r));
    try testing.expectEqual(@as(c_int, -EINVAL), zig_soma(1, 2, null));
}

test "identificação das operações" {
    var req: Request = .{ .a = 100, .b = 4, .resultado = 0 };
    try testing.expectEqual(@as(c_int, 0), zigcalc_executar(4, &req));
    try testing.expectEqual(@as(i32, 25), req.resultado);
    try testing.expectEqual(@as(c_int, 0), zigcalc_executar(1, &req));
    try testing.expectEqual(@as(i32, 104), req.resultado);
    try testing.expectEqual(@as(c_int, -ENOTTY), zigcalc_executar(0, &req));
    try testing.expectEqual(@as(c_int, -ENOTTY), zigcalc_executar(99, &req));
    try testing.expectEqual(@as(c_int, -ENOTTY), zigcalc_executar(1000, &req));
    try testing.expectEqual(@as(c_int, -EINVAL), zigcalc_executar(1, null));
    req = .{ .a = 10, .b = 0, .resultado = 7 };
    try testing.expectEqual(@as(c_int, -EDOM), zigcalc_executar(4, &req));
    try testing.expectEqual(@as(i32, 7), req.resultado);
}
