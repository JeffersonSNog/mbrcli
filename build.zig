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

    const validation = b.createModule(.{
        .root_source_file = b.path("src/validation.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "mbr", .module = mbr },
            .{ .name = "partition", .module = partition },
        },
    });

    const imports: []const std.Build.Module.Import = &.{
        .{ .name = "mbr", .module = mbr },
        .{ .name = "partition", .module = partition },
        .{ .name = "validation", .module = validation },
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
        "tests/validation_test.zig",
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

    const repl = b.addExecutable(.{
        .name = "repl",
        .root_module = b.createModule(.{
            .root_source_file = b.path("repl/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    b.installArtifact(repl);

    const repl_run = b.addRunArtifact(repl);
    repl_run.step.dependOn(b.getInstallStep());
    b.step("repl", "Executa o REPL").dependOn(&repl_run.step);

    const zigsh = b.addExecutable(.{
        .name = "zigsh",
        .root_module = b.createModule(.{
            .root_source_file = b.path("zigsh/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    b.installArtifact(zigsh);

    const zigsh_run = b.addRunArtifact(zigsh);
    zigsh_run.step.dependOn(b.getInstallStep());
    b.step("zigsh", "Executa o zigsh").dependOn(&zigsh_run.step);

    const zigsh_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/zigsh_parser_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zigsh_parser", .module = b.createModule(.{
                    .root_source_file = b.path("zigsh/parser.zig"),
                    .target = target,
                    .optimize = optimize,
                }) },
            },
        }),
    });
    test_step.dependOn(&b.addRunArtifact(zigsh_tests).step);

    const gen = b.addExecutable(.{
        .name = "fixtures",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/fixtures.zig"),
            .target = b.graph.host,
        }),
    });
    const gen_run = b.addRunArtifact(gen);
    gen_run.setCwd(b.path("."));
    b.step("fixtures", "Gera as imagens de exemplo em fixtures/").dependOn(&gen_run.step);
}
