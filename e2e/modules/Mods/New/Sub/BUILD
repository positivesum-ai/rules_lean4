load("@rules_lean4//lean:defs.bzl", "lean_library", "lean_proof_test")

# The sources and this file, for //:gazelle_test.
filegroup(
    name = "srcs",
    srcs = glob(["*.lean"]) + ["BUILD"],
    visibility = ["//:__pkg__"],
)

lean_library(
    name = "Deep",
    src = "Deep.lean",
    module = "Mods.New.Sub.Deep",
    visibility = ["//visibility:public"],
    deps = [
        "//Mods:Plain",
        "//Mods/New:Leaf",
    ],
)

lean_proof_test(
    name = "proofs_test",
    deps = [":Deep"],
)
