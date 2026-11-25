"""The `lean` module extension: the Lean toolchain, and prebuilt modules of lake packages.

    lean = use_extension("@rules_lean4//lean:extensions.bzl", "lean")
    lean.toolchain(version = "4.36.0", sha256 = {"darwin_aarch64": "...", ...})
    lean.packages(lock = "//proofs:lean.lock.json")
    use_repo(lean, "lean_toolchains", "mathlib")
    register_toolchains("@lean_toolchains//:all")

`toolchain` downloads the Lean release for each platform (one fetched, the exec platform's),
checked against its sha256. `packages` reads a lock written by `@rules_lean4//lean/repin` and makes
a repository per lake package (`@mathlib`, `@batteries`, `@aesop`, ...) holding a
`lean_prebuilt_module` per module the lock lists, named by the module
(`@mathlib//:Mathlib.Order.Lattice`), its deps its imports, with their kinds. Each
module's files come from its `.ltar` in Mathlib's cache, downloaded by Bazel's downloader
against the lock's sha256 (so the repository cache keeps them) and unpacked with the
toolchain's `leantar`. No lake, git or second toolchain runs.
"""

PLATFORMS = {
    # platform: (release artifact, exec constraints)
    "darwin_aarch64": ("darwin_aarch64", ["@platforms//os:macos", "@platforms//cpu:aarch64"]),
    "darwin_x86_64": ("darwin", ["@platforms//os:macos", "@platforms//cpu:x86_64"]),
    "linux_aarch64": ("linux_aarch64", ["@platforms//os:linux", "@platforms//cpu:aarch64"]),
    "linux_x86_64": ("linux", ["@platforms//os:linux", "@platforms//cpu:x86_64"]),
}

_TOOLCHAIN_BZL = str(Label("//lean:toolchain.bzl"))
_DEFS_BZL = str(Label("//lean:defs.bzl"))
_TOOLCHAIN_TYPE = str(Label("//lean:toolchain_type"))

def _host_platform(rctx):
    """The platform this fetch runs on (read at fetch time, so no lock file pins one)."""
    os = rctx.os.name.lower()
    arm = rctx.os.arch.lower() in ("aarch64", "arm64")
    if "mac" in os:
        return "darwin_aarch64" if arm else "darwin_x86_64"
    if "linux" in os:
        return "linux_aarch64" if arm else "linux_x86_64"
    fail("Lean: no release for " + rctx.os.name)

# ── The toolchain ────────────────────────────────────────────────────────────

_RELEASE_BUILD = """\
load("{toolchain_bzl}", "lean_toolchain")

package(default_visibility = ["//visibility:public"])

exports_files(glob(["bin/*"]))

lean_toolchain(
    name = "lean",
    files = glob(
        ["lib/lean/**"],
        # Static libraries are for linking executables (cc_files), not for lean itself.
        exclude = ["lib/lean/**/*.a"],
    ),
    cc_files = glob(
        [
            "bin/clang",
            "bin/ld.lld",
            "bin/ld64.lld",
            "bin/lld",
            "include/**",
            "lib/*.a",
            "lib/*.dylib",
            "lib/*.so*",
            "lib/clang/**",
            "lib/glibc/**",
            "lib/libc/**",
            "lib/lean/*.a",
            # leanc's own shared libraries.
            "lib/lean/*.dylib",
            "lib/lean/*.so",
        ],
        allow_empty = True,
    ),
    lean = "bin/lean",
    leanc = "bin/leanc",
    leanchecker = "bin/leanchecker",
    leantar = "bin/leantar",
    version = "{version}",
)
"""

def _lean_release_impl(rctx):
    artifact = PLATFORMS[rctx.attr.platform][0]
    prefix = "lean-{}-{}".format(rctx.attr.version, artifact)
    rctx.download_and_extract(
        url = "https://github.com/leanprover/lean4/releases/download/v{}/{}.tar.zst".format(rctx.attr.version, prefix),
        sha256 = rctx.attr.sha256,
        stripPrefix = prefix,
    )
    rctx.file("BUILD.bazel", _RELEASE_BUILD.format(toolchain_bzl = _TOOLCHAIN_BZL, version = rctx.attr.version))

lean_release = repository_rule(
    implementation = _lean_release_impl,
    doc = "A Lean release, from its GitHub release, checked against its sha256.",
    attrs = {
        "version": attr.string(mandatory = True),
        "platform": attr.string(mandatory = True, values = PLATFORMS.keys()),
        "sha256": attr.string(mandatory = True),
    },
)

def _lean_toolchains_impl(rctx):
    rctx.file("BUILD.bazel", "\n".join([
        """toolchain(
    name = "{p}",
    exec_compatible_with = {c},
    toolchain = "@lean_{p}//:lean",
    toolchain_type = "{t}",
)
""".format(p = p, c = json.encode(c), t = _TOOLCHAIN_TYPE)
        for p, (_, c) in PLATFORMS.items()
    ]))

lean_toolchains = repository_rule(
    implementation = _lean_toolchains_impl,
    doc = "The toolchain() of each platform's release, for register_toolchains.",
)

# ── Prebuilt modules from Mathlib's cache ────────────────────────────────────

def _lean_cache_package_impl(rctx):
    modules = json.decode(rctx.attr.modules)

    # Every module's .ltar at once, each checked against the lock.
    pending = [
        rctx.download(
            url = rctx.attr.url + e["hash"] + ".ltar",
            output = "ltar/{}.ltar".format(e["hash"]),
            sha256 = e["sha256"],
            block = False,
        )
        for e in modules.values()
    ]
    for p in pending:
        p.wait()

    leantar = rctx.path(rctx.attr.leantar[_host_platform(rctx)])
    rctx.file("x/.keep", "")
    result = rctx.execute(
        [leantar, "-C", "x", "-x"] + ["ltar/{}.ltar".format(e["hash"]) for e in modules.values()],
        timeout = 1800,
    )
    if result.return_code != 0:
        fail("leantar failed:\n" + result.stderr)
    rctx.delete("ltar")

    # lake's layout: Mathlib's own files under .lake/build, a dependency's under
    # .lake/packages/<name>/.lake/build. Keep lib/ (.olean, .ir, ...) and ir/ (.c).
    base = rctx.path("x/.lake/build")
    packages = rctx.path("x/.lake/packages")
    if packages.exists:
        dirs = packages.readdir()
        if len(dirs) != 1:
            fail("{}: modules of more than one lake package: {}".format(rctx.attr.name, dirs))
        base = dirs[0].get_child(".lake").get_child("build")
    rctx.rename(base.get_child("lib").get_child("lean"), "lib")
    if base.get_child("ir").exists:
        rctx.rename(base.get_child("ir"), "ir")
    rctx.delete("x")

    lines = [
        'load("{}", "lean_prebuilt_module")'.format(_DEFS_BZL),
        "",
        'package(default_visibility = ["//visibility:public"])',
        "",
    ]
    for module in sorted(modules):
        stem = module.replace(".", "/")
        attrs = {"name": module, "module": module, "olean": "lib/{}.olean".format(stem)}
        if not rctx.path(attrs["olean"]).exists:
            fail("{}: {} is not in its cache file".format(module, attrs["olean"]))
        for attr, path in [
            ("olean_server", "lib/{}.olean.server"),
            ("olean_private", "lib/{}.olean.private"),
            ("ir_sig", "lib/{}.ir.sig"),
            ("ir", "lib/{}.ir"),
            ("c", "ir/{}.c"),
        ]:
            if rctx.path(path.format(stem)).exists:
                attrs[attr] = path.format(stem)
        lines.append("lean_prebuilt_module(")
        for k in ["name", "module", "olean", "olean_server", "olean_private", "ir_sig", "ir", "c"]:
            if k in attrs:
                lines.append("    {} = {},".format(k, json.encode(attrs[k])))
        for k in ["deps", "private_deps", "meta_deps", "import_all_deps"]:
            if modules[module][k]:
                lines.append("    {} = {},".format(k, json.encode(modules[module][k])))
        lines.append(")")
        lines.append("")
    rctx.file("BUILD.bazel", "\n".join(lines))

lean_cache_package = repository_rule(
    implementation = _lean_cache_package_impl,
    doc = "A lake package's modules, prebuilt, from Mathlib's cache.",
    attrs = {
        "modules": attr.string(
            mandatory = True,
            doc = "JSON: module -> {hash, sha256, deps, private_deps, meta_deps, import_all_deps (labels)}.",
        ),
        "url": attr.string(mandatory = True, doc = "The cache's file URL prefix (`<url><hash>.ltar`)."),
        "leantar": attr.string_keyed_label_dict(mandatory = True, doc = "Each platform's leantar."),
    },
)

# ── The extension ────────────────────────────────────────────────────────────

def _repo_name(package):
    return package.lower()

def _lean_impl(mctx):
    version = None
    locks = []
    for mod in mctx.modules:
        for tag in mod.tags.toolchain:
            if version and tag.version != version:
                fail("lean.toolchain: two versions, {} and {}".format(version, tag.version))
            version = tag.version
            for p in PLATFORMS:
                if p not in tag.sha256:
                    fail("lean.toolchain: no sha256 for " + p)
                lean_release(name = "lean_" + p, version = version, platform = p, sha256 = tag.sha256[p])
        locks += [tag.lock for tag in mod.tags.packages]
    if not version:
        fail("lean.toolchain(version = ...) is required")
    lean_toolchains(name = "lean_toolchains")

    made = {}
    for lock_label in locks:
        lock = json.decode(mctx.read(lock_label))
        if lock["lean"] != version:
            fail("{} is for Lean {}, the toolchain is {}: run @rules_lean4//lean/repin".format(lock_label, lock["lean"], version))
        repo = {m: _repo_name(e["package"]) for m, e in lock["modules"].items()}
        by_repo = {}
        for m, e in lock["modules"].items():
            label = lambda i: ":" + i if repo[i] == repo[m] else "@{}//:{}".format(repo[i], i)
            by_repo.setdefault(repo[m], {})[m] = {
                "hash": e["hash"],
                "sha256": e["sha256"],
                "deps": [label(i) for i in e["imports"]],
                "private_deps": [label(i) for i in e.get("private", [])],
                "meta_deps": [label(i) for i in e.get("meta", [])],
                "import_all_deps": [label(i) for i in e.get("all", [])],
            }
        for name, modules in by_repo.items():
            if name in made:
                fail("lean.packages: package {} in both {} and {}".format(name, made[name], lock_label))
            made[name] = lock_label
            lean_cache_package(
                name = name,
                modules = json.encode(modules),
                url = lock["url"],
                leantar = {p: "@lean_{}//:bin/leantar".format(p) for p in PLATFORMS},
            )

    # Its repositories follow from the tags and the locks alone: nothing for MODULE.bazel.lock
    # to keep (which would otherwise copy every lock into it).
    return mctx.extension_metadata(reproducible = True)

lean = module_extension(
    implementation = _lean_impl,
    tag_classes = {
        "toolchain": tag_class(attrs = {
            "version": attr.string(mandatory = True, doc = "The Lean release (`4.36.0`), as the lean-toolchain file's."),
            "sha256": attr.string_dict(mandatory = True, doc = "Each platform's release archive's sha256."),
        }),
        "packages": tag_class(attrs = {
            "lock": attr.label(mandatory = True, doc = "A lock written by @rules_lean4//lean/repin."),
        }),
    },
)
