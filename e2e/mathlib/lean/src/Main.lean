import Demo.Group

/-- Prints `twice 21`. -/
def main : IO Unit :=
  IO.println s!"twice 21 = {Demo.twice (21 : Nat)}"
