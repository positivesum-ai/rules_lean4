import Mathlib.Order.Lattice

/-! A lattice fact, proved with Mathlib. -/

namespace Demo

/-- The meet of a lattice element with its join with another. -/
def absorb {α : Type*} [Lattice α] (a b : α) : α := a ⊓ (a ⊔ b)

theorem absorb_eq {α : Type*} [Lattice α] (a b : α) : absorb a b = a := by
  simp [absorb]

end Demo
