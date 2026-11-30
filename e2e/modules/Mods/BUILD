load("@rules_lean4//lean:defs.bzl", "lean_library", "lean_proof_test")

# The sources and this file, for //:gazelle_test.
filegroup(
    name = "srcs",
    srcs = glob(["*.lean"]) + ["BUILD"],
    visibility = ["//:__pkg__"],
)

lean_library(
    name = "All",
    src = "All.lean",
    import_all_deps = [":Base"],
    is_module = True,
    module = "Mods.All",
    private_deps = [":Base"],
    visibility = ["//visibility:public"],
    deps = [":Base"],
)

lean_library(
    name = "Base",
    src = "Base.lean",
    is_module = True,
    module = "Mods.Base",
    visibility = ["//visibility:public"],
)

lean_library(
    name = "Chain",
    src = "Chain.lean",
    is_module = True,
    module = "Mods.Chain",
    visibility = ["//visibility:public"],
    deps = [":Base"],
)

lean_library(
    name = "Extra",
    src = "Extra.lean",
    is_module = True,
    module = "Mods.Extra",
    private_deps = ["//Mods/New:Leaf"],
    visibility = ["//visibility:public"],
    deps = ["//Mods/New:Leaf"],
)

lean_library(
    name = "Main",
    src = "Main.lean",
    is_module = True,
    module = "Mods.Main",
    private_deps = [":Top"],
    visibility = ["//visibility:public"],
    deps = [":Top"],
)

lean_library(
    name = "Meta",
    src = "Meta.lean",
    is_module = True,
    meta_deps = [":Base"],
    module = "Mods.Meta",
    visibility = ["//visibility:public"],
    deps = [":Base"],
)

lean_library(
    name = "Plain",
    src = "Plain.lean",
    module = "Mods.Plain",
    visibility = ["//visibility:public"],
    deps = [
        ":All",
        ":Top",
    ],
)

lean_library(
    name = "Top",
    src = "Top.lean",
    is_module = True,
    module = "Mods.Top",
    private_deps = [":Chain"],
    visibility = ["//visibility:public"],
    deps = [":Chain"],
)

lean_proof_test(
    name = "proofs_test",
    deps = [
        ":All",
        ":Base",
        ":Chain",
        ":Extra",
        ":Main",
        ":Meta",
        ":Plain",
        ":Top",
    ],
)
