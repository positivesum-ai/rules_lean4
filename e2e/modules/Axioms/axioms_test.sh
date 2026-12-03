#!/usr/bin/env bash
# lean_proof_test fails on a declaration that rests on an axiom its `axioms` does not allow,
# naming the declaration and the axiom: each of these tests fails, with these lines.
set -euo pipefail

# fails <test> <line>...: the test fails, and its output has each line.
fails() {
	local test="$1" out
	shift
	if out="$("$test" 2>&1)"; then
		echo "$test passed; it should fail. Its output:" >&2
		echo "$out" >&2
		exit 1
	fi
	for line in "$@"; do
		if ! grep -qxF -- "$line" <<<"$out"; then
			echo "$test failed without the line \`$line\`. Its output:" >&2
			echo "$out" >&2
			exit 1
		fi
	done
}

# A `sorry`, in a module-system file's private part.
fails "$1" \
	'Axioms.Sorry: 1 of its declarations rest on axioms that are not allowed:' \
	'  unproved: sorryAx (a `sorry`)' \
	'Allowed (lean_proof_test'"'"'s `axioms`): propext, Classical.choice, Quot.sound.'
# A `sorry` in a module it imports: found through the import.
fails "$2" '  viaUnproved: sorryAx (a `sorry`)'
# An axiom the module declares, and what rests on it.
fails "$3" \
	'Axioms.Declared: 2 of its declarations rest on axioms that are not allowed:' \
	'  magic: magic' \
	'  viaMagic: magic'
# The standard axioms, where `axioms = []`.
fails "$4" \
	'  decided: propext, Classical.choice, Quot.sound' \
	'Allowed (lean_proof_test'"'"'s `axioms`): none.'
