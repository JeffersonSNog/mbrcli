const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const mbr = b.createModule(.{
        .root_source_file = b.path("src/mbr.zig"),
        .target = target,
        .optimize = optimize,
    });

    const partition = b.createModule(.{
        .root_source_file = b.path("src/partition.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "mbr", .module = mbr },
        },
    });

    const imports: []const std.Build.Module.Import = &.{
        .{ .name = "mbr", .module = mbr },
        .{ .name = "partition", .module = partition },
    };

    const exe = b.addExecutable(.{
        .name = "mbrcli",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = imports,
        }),
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| run_cmd.addArgs(args);
    b.step("run", "Executa o mbrcli").dependOn(&run_cmd.step);

    const test_step = b.step("test", "Executa os testes");
    const test_files = [_][]const u8{
        "tests/mbr_test.zig",
        "tests/partition_test.zig",
    };
    for (test_files) |file| {
        const t = b.addTest(.{
            .root_module = b.createModule(.{
                .root_source_file = b.path(file),
                .target = target,
                .optimize = optimize,
                .imports = imports,
            }),
        });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }
}
