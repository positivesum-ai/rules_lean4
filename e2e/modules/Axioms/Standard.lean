module

/-! A module on Lean's three standard axioms, which `lean_proof_test` allows by default. -/

/-- Excluded middle: `propext`, `Classical.choice` and `Quot.sound`. -/
public theorem decided (p : Prop) : p ∨ ¬p := Classical.em p
