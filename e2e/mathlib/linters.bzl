"""The Lean lint aspect, as a user declares it: Batteries' #lint and an import shake.

    bazel build //... --aspects=//:linters.bzl%lean --output_groups=rules_lint_human \
        --@rules_lean4//lean:lint_fail_on_violation
"""

load("@rules_lean4//lean:lint.bzl", "lint_lean_aspect")

lean = lint_lean_aspect(linters = Label("@batteries//:Batteries.Tactic.Lint"))
