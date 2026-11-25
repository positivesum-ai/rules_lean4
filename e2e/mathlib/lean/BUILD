# The modules are below src/ (lake's srcDir); this directory (a scratch file) is not one.
# gazelle:lean_root lean/src

load("@rules_lean4//lean:lock.bzl", "lean_lock")

# The lock of the lake package here (lakefile.toml), whose modules are below src/:
# bazel run //lean:lean_lock.update (after `lake update` and `lake exe cache get` here).
lean_lock(
    name = "lean_lock",
    srcs = [
        "//lean/src:lean_srcs",
        "//lean/src/Demo:lean_srcs",
    ],
    # The lint aspect's linters (//:linters.bzl), which no source imports.
    extra_modules = ["Batteries.Tactic.Lint"],
    lakefile = "lakefile.toml",
    src_root = "src",
)

# This file and the scratch file beside the lakefile, for //:gazelle_test.
filegroup(
    name = "gazelle_inputs",
    srcs = [
        "BUILD",
        "Scratch.lean",
    ],
    visibility = ["//:__pkg__"],
)
