module

public import Mods.Chain

/-! A module in a directory of its own, imported from the one above it. -/

/-- One more than `chain`, exposed. -/
@[expose] public def leaf : Nat := chain + 1
