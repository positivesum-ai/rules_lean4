module

public import Mods.Base

/-! A public import: its importers see `Mods.Base` too. -/

/-- One more than `pub`, exposed: its value needs `Mods.Base`, so the import stays public. -/
@[expose] public def chain : Nat := pub + 1
