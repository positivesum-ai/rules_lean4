# The module system: module-system files (`module`) and their import kinds (public,
# private, `meta`, `import all`), a plain file importing them, an executable and its test.
# The modules are gazelle's (`bazel run gazelle`).
# gazelle:lean_root .
# gazelle:build_file_name BUILD
# gazelle:exclude Axioms

load("@rules_lean4//lean:defs.bzl", "lean_binary")
load("@rules_shell//shell:sh_test.bzl", "sh_test")

lean_binary(
    name = "main",
    main = "//Mods:Main",
)

# Its C compiles and links, and it runs: `top` is `chain + pub`, 2 + 1.
sh_test(
    name = "main_test",
    srcs = ["main_test.sh"],
    args = ["$(rootpath :main)"],
    data = [":main"],
)

# The gazelle extension generates the BUILD files under Mods as they are committed, writes
# them again when their Lean targets are deleted, and writes one for a new directory.
sh_test(
    name = "gazelle_test",
    srcs = ["gazelle_test.sh"],
    args = [
        "$(rootpath @multitool//tools/gazelle)",
        "$(rootpath @rules_lean4//gazelle:lean.axl)",
        "$(rootpath @buildozer//:buildozer)",
    ],
    data = [
        "BUILD",
        "MODULE.bazel",
        "//Mods:srcs",
        "//Mods/New:srcs",
        "//Mods/New/Sub:srcs",
        "@buildozer",
        "@multitool//tools/gazelle",
        "@rules_lean4//gazelle:lean.axl",
    ],
)

# prune deletes the target of a deleted file, and nothing else.
sh_test(
    name = "prune_test",
    srcs = ["prune_test.sh"],
    args = [
        "$(rootpath @rules_lean4//lean/prune)",
        "$(rootpath @buildozer//:buildozer)",
    ],
    data = [
        "BUILD",
        "MODULE.bazel",
        "//Mods:srcs",
        "@buildozer",
        "@rules_lean4//lean/prune",
    ],
)
