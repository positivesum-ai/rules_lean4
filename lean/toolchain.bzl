"""The Lean toolchain: a Lean release's binaries and its own libraries (Init, Std, Lean, Lake).

leanc, the release's C compiler (its own clang), compiles and links executables.
"""

TOOLCHAIN_TYPE = Label("//lean:toolchain_type")

def _lean_toolchain_impl(ctx):
    return [platform_common.ToolchainInfo(
        lean = struct(
            lean = ctx.executable.lean,
            leanchecker = ctx.executable.leanchecker,
            leantar = ctx.executable.leantar,
            leanc = ctx.executable.leanc,
            # What lean reads besides the binary: its shared libraries and the .olean files of
            # Init, Std, Lean and Lake, found beside it (`lean --print-libdir`).
            files = depset(ctx.files.files),
            # What leanc reads besides lean's files: its clang and linker, the C headers, and
            # the static libraries an executable links (Lean's own, gmp, libuv, OpenSSL).
            cc_files = depset(ctx.files.cc_files),
            version = ctx.attr.version,
        ),
    )]

lean_toolchain = rule(
    implementation = _lean_toolchain_impl,
    attrs = {
        "lean": attr.label(allow_single_file = True, executable = True, cfg = "exec", mandatory = True),
        "leanchecker": attr.label(allow_single_file = True, executable = True, cfg = "exec", mandatory = True),
        "leantar": attr.label(allow_single_file = True, executable = True, cfg = "exec", mandatory = True),
        "leanc": attr.label(allow_single_file = True, executable = True, cfg = "exec", mandatory = True),
        "files": attr.label_list(allow_files = True, cfg = "exec"),
        "cc_files": attr.label_list(allow_files = True, cfg = "exec"),
        "version": attr.string(mandatory = True),
    },
)
