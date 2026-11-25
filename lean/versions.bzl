"""The Lean releases these rules know: each platform's archive's sha256, from GitHub.

`lean.toolchain(version = ...)` needs no sha256 for a version listed here. Add one with
`python3 tools/add_lean_version.py <version>`, which reads the digests GitHub reports.
"""

DEFAULT_VERSION = "4.36.0"

LEAN_VERSIONS = {
    "4.36.0": {
        "darwin_aarch64": "49acada8749ad1343eff1224a3d2510ac61ed53363d37b5e738e8c587e7deabd",
        "darwin_x86_64": "476f9dcf7bee6a070e39a6b15cab7ada48b0086bd91d6e61aa1a454d3da409ce",
        "linux_aarch64": "35471998152191ef809418ce5bf61f8fc5f209e5e3be05b48bdc4949fdb3e726",
        "linux_x86_64": "2b7ab1ed8b92d2e6abfaf41344823b510064dbc9c0260cac73eb496ab2dea6eb",
    },
}
