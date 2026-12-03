module

/-! A proof by `native_decide`, which declares an axiom of its own for each use. -/

/-- Decided by running compiled code, which the kernel takes on trust. -/
public theorem big : 2 ^ 10 = 1024 := by native_decide
