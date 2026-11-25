# The module system: module-system files (`module`) and their import kinds (public,
# private, `meta`, `import all`), a plain file importing them, an executable and its test.
# The modules are gazelle's (`bazel run gazelle`).
# gazelle:lean_root .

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
