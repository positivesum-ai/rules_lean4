load("@rules_lean4//lean:defs.bzl", "lean_library", "lean_proof_test")

# gazelle:lean_root lean/src

# The sources, for //lean:lean_lock_test and //:gazelle_test.
filegroup(
    name = "lean_srcs",
    srcs = glob(["*.lean"]) + ["BUILD"],
    visibility = ["//:__subpackages__"],
)

lean_library(
    name = "Demo",
    src = "Demo.lean",
    module = "Demo",
    visibility = ["//visibility:public"],
    deps = [
        "//lean/src/Demo:Group",
        "//lean/src/Demo:Lattice",
    ],
)

lean_library(
    name = "Main",
    src = "Main.lean",
    module = "Main",
    visibility = ["//visibility:public"],
    deps = ["//lean/src/Demo:Group"],
)

lean_proof_test(
    name = "proofs_test",
    deps = [
        ":Demo",
        ":Main",
    ],
)
