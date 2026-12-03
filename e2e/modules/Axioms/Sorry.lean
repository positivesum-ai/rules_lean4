module

/-! A module whose proof is a `sorry`: the compile warns, and the kernel accepts it. -/

/-- Proved by `sorry`. -/
public theorem unproved (n : Nat) : n + 0 = n := sorry
