#!/usr/bin/env python3
"""Add a Lean release to lean/versions.bzl, its archives' sha256s from GitHub's release API.

    python3 tools/add_lean_version.py 4.37.0

GitHub reports each release asset's digest (`sha256:...`); this reads them, so nothing is
downloaded. Set GITHUB_TOKEN to raise the API's rate limit.
"""

import json
import os
import re
import sys
import urllib.request
from pathlib import Path

# Our platform names -> the release's artifact suffix (as lean/extensions.bzl's PLATFORMS).
ARTIFACTS = {
    "darwin_aarch64": "darwin_aarch64",
    "darwin_x86_64": "darwin",
    "linux_aarch64": "linux_aarch64",
    "linux_x86_64": "linux",
}
VERSIONS = Path(__file__).resolve().parent.parent / "lean" / "versions.bzl"


def digests(version):
    url = f"https://api.github.com/repos/leanprover/lean4/releases/tags/v{version}"
    request = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json"})
    if token := os.environ.get("GITHUB_TOKEN"):
        request.add_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(request) as response:
        assets = {a["name"]: a.get("digest") for a in json.load(response)["assets"]}
    out = {}
    for platform, artifact in ARTIFACTS.items():
        name = f"lean-{version}-{artifact}.tar.zst"
        digest = assets.get(name)
        if not digest or not digest.startswith("sha256:"):
            sys.exit(f"{name}: not in the release, or no sha256 digest")
        out[platform] = digest.removeprefix("sha256:")
    return out


def main():
    if len(sys.argv) != 2 or not re.fullmatch(r"\d+\.\d+\.\d+(-rc\d+)?", sys.argv[1]):
        sys.exit("usage: add_lean_version.py <version, e.g. 4.37.0>")
    version = sys.argv[1]
    entry = f'    "{version}": {{\n' + "".join(
        f'        "{p}": "{h}",\n' for p, h in sorted(digests(version).items())
    ) + "    },\n"
    text = VERSIONS.read_text()
    if f'"{version}":' in text:
        sys.exit(f"{version} is already in {VERSIONS}")
    marker = "LEAN_VERSIONS = {\n"
    VERSIONS.write_text(text.replace(marker, marker + entry, 1))
    print(f"{VERSIONS}: added {version}; make it DEFAULT_VERSION if it is the newest")


if __name__ == "__main__":
    main()
