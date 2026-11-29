pub const Request = extern struct {
    a: i32,
    b: i32,
    resultado: i32,
};

pub const magic: u8 = 'z';

pub const Operacao = enum(u8) {
    soma = 1,
    sub = 2,
    mult = 3,
    div = 4,
};

comptime {
    if (@sizeOf(Request) != 12) @compileError("Request deve ter 12 bytes");
    if (@offsetOf(Request, "a") != 0 or @offsetOf(Request, "b") != 4 or @offsetOf(Request, "resultado") != 8)
        @compileError("layout de Request incompatível com struct zigcalc_req");
}
