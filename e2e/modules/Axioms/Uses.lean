import Axioms.Sorry

/-! A plain file with no `sorry` of its own, whose theorem rests on another module's. -/

/-- Rests on `unproved`, and so on its `sorry`. -/
theorem viaUnproved : 2 + 0 = 2 := unproved 2
