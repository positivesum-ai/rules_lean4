load("@rules_lean4//lean:defs.bzl", "lean_binary")
load("@rules_shell//shell:sh_test.bzl", "sh_test")

exports_files(["linters.bzl"])

# An executable importing Mathlib: its modules' C, from Mathlib's cache, compiled and linked.
lean_binary(
    name = "demo",
    main = "//lean/src:Main",
)

sh_test(
    name = "demo_test",
    srcs = ["demo_test.sh"],
    args = ["$(rootpath :demo)"],
    data = [":demo"],
)

# The gazelle extension generates lean/src's BUILD files as they are committed, and leaves
# lean/ (a scratch file beside the lakefile, below no lean_root) alone.
sh_test(
    name = "gazelle_test",
    srcs = ["gazelle_test.sh"],
    args = [
        "$(rootpath @multitool//tools/gazelle)",
        "$(rootpath @rules_lean4//gazelle:lean.axl)",
    ],
    data = [
        "BUILD",
        "MODULE.bazel",
        "//lean:gazelle_inputs",
        "//lean/src:lean_srcs",
        "//lean/src/Demo:lean_srcs",
        "@multitool//tools/gazelle",
        "@rules_lean4//gazelle:lean.axl",
    ],
)
