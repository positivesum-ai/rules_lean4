/-! A mutual inductive, one of whose types rests on a `sorry`: so does the other, and what
uses either. -/

/-- A number nobody gave. -/
def bad : Nat := sorry

mutual
  /-- Even, with a `Fin bad` it has no use for. -/
  inductive Ev : Type
    | z : Ev
    | s : Od → Fin bad → Ev
  /-- Odd: no `sorry` of its own, but `Ev`'s. -/
  inductive Od : Type
    | z : Od
    | s : Ev → Od
end

/-- Names `Od` alone. -/
theorem onlyOd : Nonempty Od := ⟨Od.z⟩
