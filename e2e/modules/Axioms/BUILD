# lean_proof_test's check of axioms: modules whose declarations rest on a `sorry`, on an
# axiom of their own and on Lean's standard three, and the tests that must fail on them.
# Written by hand: gazelle is kept out (`# gazelle:exclude Axioms`, above), as its
# proofs_test would be of modules that must not pass.

load("@rules_lean4//lean:defs.bzl", "STANDARD_AXIOMS", "lean_library", "lean_proof_test")
load("@rules_shell//shell:sh_test.bzl", "sh_test")

lean_library(
    name = "Sorry",
    src = "Sorry.lean",
    is_module = True,
    module = "Axioms.Sorry",
)

lean_library(
    name = "Uses",
    src = "Uses.lean",
    module = "Axioms.Uses",
    deps = [":Sorry"],
)

lean_library(
    name = "Declared",
    src = "Declared.lean",
    is_module = True,
    module = "Axioms.Declared",
)

lean_library(
    name = "Standard",
    src = "Standard.lean",
    is_module = True,
    module = "Axioms.Standard",
)

lean_library(
    name = "MainA",
    src = "MainA.lean",
    is_module = True,
    module = "Axioms.MainA",
)

lean_library(
    name = "MainB",
    src = "MainB.lean",
    is_module = True,
    module = "Axioms.MainB",
)

lean_library(
    name = "Mutual",
    src = "Mutual.lean",
    module = "Axioms.Mutual",
)

lean_library(
    name = "Native",
    src = "Native.lean",
    is_module = True,
    module = "Axioms.Native",
)

# The standard axioms are allowed by default.
lean_proof_test(
    name = "standard_test",
    deps = [":Standard"],
)

# A module's own axiom and a `sorry` pass where the test allows them by name, and
# `native_decide`'s axioms where it allows that tactic.
lean_proof_test(
    name = "allowed_test",
    axioms = STANDARD_AXIOMS + [
        "magic'",
        "native_decide",
        "sorryAx",
    ],
    deps = [
        ":Declared",
        ":Mutual",
        ":Native",
        ":Sorry",
        ":Uses",
    ],
)

# Two executables' `main` modules, as gazelle's proofs_test of their directory lists them:
# they cannot be imported together, and each is checked apart.
lean_proof_test(
    name = "mains_test",
    deps = [
        ":MainA",
        ":MainB",
    ],
)

# These fail, as :axioms_test checks: a `sorry`, a `sorry` in a module imported, an axiom
# declared, the standard axioms where none is allowed, a `sorry` in a mutual inductive,
# `native_decide`, and a `sorry` in one of three modules that cannot be imported together.
[
    lean_proof_test(
        name = name,
        axioms = axioms,
        tags = ["manual"],
        deps = deps,
    )
    for name, deps, axioms in [
        (
            "sorry_fails",
            [":Sorry"],
            None,
        ),
        (
            "uses_fails",
            [":Uses"],
            None,
        ),
        (
            "declared_fails",
            [":Declared"],
            None,
        ),
        (
            "standard_fails",
            [":Standard"],
            [],
        ),
        (
            "mutual_fails",
            [":Mutual"],
            None,
        ),
        (
            "native_fails",
            [":Native"],
            None,
        ),
        (
            "apart_fails",
            [
                ":MainA",
                ":MainB",
                ":Sorry",
            ],
            None,
        ),
    ]
]

sh_test(
    name = "axioms_test",
    srcs = ["axioms_test.sh"],
    args = [
        "$(rootpath :sorry_fails)",
        "$(rootpath :uses_fails)",
        "$(rootpath :declared_fails)",
        "$(rootpath :standard_fails)",
        "$(rootpath :mutual_fails)",
        "$(rootpath :native_fails)",
        "$(rootpath :apart_fails)",
    ],
    data = [
        ":apart_fails",
        ":declared_fails",
        ":mutual_fails",
        ":native_fails",
        ":sorry_fails",
        ":standard_fails",
        ":uses_fails",
    ],
)
