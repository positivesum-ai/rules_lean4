# Contributing

## Layout

| Path                   | What                                                               |
| ---------------------- | ------------------------------------------------------------------ |
| `lean/defs.bzl`        | the rules: `lean_library`, `lean_proof_test`, `lean_binary`, ...   |
| `lean/toolchain.bzl`   | the toolchain rule and its type                                    |
| `lean/extensions.bzl`  | the `lean` module extension: releases and cache packages           |
| `lean/versions.bzl`    | the Lean releases whose sha256s are known                          |
| `lean/lock.bzl`        | `lean_lock`: a package's lock, its update target and test          |
| `lean/lint.bzl`        | the lint aspect (Batteries' `#lint` and the import shake)          |
| `lean/repin/`          | the lock writer (`repin.py`) and its unit tests                    |
| `lean/prune/`          | deletes the targets of deleted files                               |
| `gazelle/lean.axl`     | the Aspect CLI gazelle (Orion) extension                           |
| `e2e/modules`          | its own module: the module system, gazelle and prune (no Mathlib)  |
| `e2e/mathlib`          | its own module: a Mathlib package, its lock, an executable, lint   |

## Tests

```bash
bazel test //...                                  # unit tests
(cd e2e/modules && bazel test //...)              # quick: no Mathlib
(cd e2e/mathlib && bazel test //...)              # fetches ~250 Mathlib modules, links C
(cd e2e/mathlib && bazel build //... --aspects=//:linters.bzl%lean \
  --output_groups=rules_lint_human --@rules_lean4//lean:lint_fail_on_violation)
bazel run //:buildifier.check                     # or //:buildifier.fix
```

The e2e modules depend on these rules through `local_path_override`, as a user's module
would through the registry; the BCR runs `e2e/modules` as its test module.

## Adding a Lean release

```bash
python3 tools/add_lean_version.py 4.37.0
```

reads each platform's archive digest from GitHub's release API and adds it to
`lean/versions.bzl`; move `DEFAULT_VERSION` if it is the newest. Then bump the e2e
modules: their `lean.toolchain`, `e2e/mathlib/lean/lean-toolchain`, the lakefile's Mathlib
`rev`, and its lock (below).

## Regenerating e2e/mathlib's lock

From a lake checkout of its dependencies:

```bash
cd e2e/mathlib/lean && lake update && lake exe cache get && cd ..
bazel run //lean:lean_lock.update
bazel run @multitool//tools/gazelle -- -repo_root=$PWD   # with ORION_EXTENSIONS_DIR=../../gazelle
```

## Releasing

Pushing a tag `vX.Y.Z` runs `release.yaml`: the archive and its attestation, the GitHub
release, then `publish.yaml`, which opens the pull request to the Bazel Central Registry.
Before the first release:

- replace `OWNER` in `.bcr/metadata.template.json` (homepage, repository, the maintainer's
  `github`) and in `publish.yaml`'s `registry_fork`, and add the maintainer's numeric
  `github_user_id`; `publish.yaml` refuses to run while `OWNER` is left;
- fork `bazelbuild/bazel-central-registry` to that owner, and add a token that may push to
  the fork as the repository secret `BCR_PUBLISH_TOKEN`.
