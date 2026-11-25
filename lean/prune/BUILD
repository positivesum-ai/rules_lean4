load("@rules_shell//shell:sh_binary.bzl", "sh_binary")

# Deletes lean_library targets whose file is gone, which gazelle cannot (run it before
# gazelle): bazel run @rules_lean4//lean/prune
sh_binary(
    name = "prune",
    srcs = ["prune.sh"],
    args = ["$(rootpath @buildozer//:buildozer)"],
    data = ["@buildozer//:buildozer"],
    visibility = ["//visibility:public"],
)
