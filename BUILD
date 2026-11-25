load("@buildifier_prebuilt//:rules.bzl", "buildifier")

# bazel run //:buildifier.check, as CI does; //:buildifier.fix formats.
buildifier(
    name = "buildifier.check",
    exclude_patterns = ["./.git/*"],
    lint_mode = "warn",
    mode = "check",
)

buildifier(
    name = "buildifier.fix",
    exclude_patterns = ["./.git/*"],
    lint_mode = "fix",
    mode = "fix",
)
