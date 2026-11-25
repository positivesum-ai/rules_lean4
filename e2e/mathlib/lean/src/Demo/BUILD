load("@rules_lean4//lean:defs.bzl", "lean_library", "lean_proof_test")

# The sources, for //lean:lean_lock_test and //:gazelle_test.
filegroup(
    name = "lean_srcs",
    srcs = glob(["*.lean"]) + ["BUILD"],
    visibility = ["//:__subpackages__"],
)

lean_library(
    name = "Group",
    src = "Group.lean",
    module = "Demo.Group",
    visibility = ["//visibility:public"],
    deps = ["@mathlib//:Mathlib.Algebra.Group.Defs"],
)

lean_library(
    name = "Lattice",
    src = "Lattice.lean",
    module = "Demo.Lattice",
    visibility = ["//visibility:public"],
    deps = ["@mathlib//:Mathlib.Order.Lattice"],
)

lean_proof_test(
    name = "proofs_test",
    deps = [
        ":Group",
        ":Lattice",
    ],
)
