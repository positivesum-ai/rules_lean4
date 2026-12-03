module

/-! A module that declares an axiom of its own (its name has a prime, as Lean's do). -/

/-- An axiom of this module's. -/
public axiom magic' (n : Nat) : n * 1 = n

/-- Rests on `magic'`. -/
public theorem viaMagic : 3 * 1 = 3 := magic' 3
