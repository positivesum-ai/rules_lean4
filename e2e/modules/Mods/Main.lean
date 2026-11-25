module

import Mods.Top

/-! An executable's main, from a module-system file. -/

/-- Prints `top`. -/
public def main : IO Unit := IO.println s!"top = {top}"
