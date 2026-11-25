import Mathlib.Algebra.Group.Defs

/-! A monoid fact, proved with Mathlib, and a definition an executable runs. -/

namespace Demo

/-- An element added to itself. -/
def twice {M : Type*} [Add M] (m : M) : M := m + m

theorem twice_zero {M : Type*} [AddMonoid M] : twice (0 : M) = 0 := by
  simp [twice]

end Demo
