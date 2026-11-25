load("@rules_python//python:py_binary.bzl", "py_binary")
load("@rules_python//python:py_library.bzl", "py_library")
load("@rules_python//python:py_test.bzl", "py_test")

exports_files(["repin.py"])

# Writes a lake package's lock. A `lean_lock` target (//lean:lock.bzl) runs it with every
# path given: `bazel run //<pkg>:<name>.update`.
py_binary(
    name = "repin",
    srcs = ["repin.py"],
    visibility = ["//visibility:public"],
)

py_test(
    name = "repin_test",
    srcs = ["repin_test.py"],
    deps = [":repin_lib"],
)

py_library(
    name = "repin_lib",
    srcs = ["repin.py"],
    imports = ["."],
)
