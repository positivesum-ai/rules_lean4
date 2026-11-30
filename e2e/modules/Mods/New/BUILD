load("@rules_lean4//lean:defs.bzl", "lean_library", "lean_proof_test")

# The sources and this file, for //:gazelle_test.
filegroup(
    name = "srcs",
    srcs = glob(["*.lean"]) + ["BUILD"],
    visibility = ["//:__pkg__"],
)

lean_library(
    name = "Leaf",
    src = "Leaf.lean",
    is_module = True,
    module = "Mods.New.Leaf",
    visibility = ["//visibility:public"],
    deps = ["//Mods:Chain"],
)

lean_proof_test(
    name = "proofs_test",
    deps = [":Leaf"],
)
