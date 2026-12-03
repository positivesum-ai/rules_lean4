"""Bazel rules for Lean 4 (defs.bzl), its toolchain and prebuilt packages (extensions.bzl)."""

load("@bazel_skylib//:bzl_library.bzl", "bzl_library")
load("@bazel_skylib//rules:common_settings.bzl", "bool_flag")

toolchain_type(
    name = "toolchain_type",
    visibility = ["//visibility:public"],
)

exports_files(glob(["*.bzl"]))

# What lean_proof_test runs to check the axioms declarations rest on.
exports_files(
    ["axioms.lean"],
    visibility = ["//visibility:public"],
)

# The lint aspect fails its action on a finding (as rules_lint's fail_on_violation does), rather
# than writing the exit code for `aspect lint` to read:
# --@rules_lean4//lean:lint_fail_on_violation
bool_flag(
    name = "lint_fail_on_violation",
    build_setting_default = False,
    visibility = ["//visibility:public"],
)

bzl_library(
    name = "toolchain",
    srcs = ["toolchain.bzl"],
    visibility = ["//visibility:public"],
)

bzl_library(
    name = "defs",
    srcs = ["defs.bzl"],
    visibility = ["//visibility:public"],
    deps = [":toolchain"],
)

bzl_library(
    name = "extensions",
    srcs = [
        "extensions.bzl",
        "versions.bzl",
    ],
    visibility = ["//visibility:public"],
)

bzl_library(
    name = "lint",
    srcs = ["lint.bzl"],
    visibility = ["//visibility:public"],
    deps = [
        ":defs",
        ":toolchain",
    ],
)

bzl_library(
    name = "lock",
    srcs = ["lock.bzl"],
    visibility = ["//visibility:public"],
    deps = [":toolchain"],
)
