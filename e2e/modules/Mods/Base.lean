module

/-! A module's public and private declarations, read by the other modules here. -/

/-- A public value. -/
public def pub : Nat := 1

/-- A private value: only an `import all` reads it. -/
def priv : Nat := 2

/-- A public value whose body is exposed, so importers reduce it. -/
@[expose] public def exposed : Nat := 3
