load("@rules_python//python:py_binary.bzl", "py_binary")

# Writes a lake package's lock: bazel run @rules_lean4//lean/repin -- <dir>
py_binary(
    name = "repin",
    srcs = ["repin.py"],
    visibility = ["//visibility:public"],
)
