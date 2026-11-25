module

public meta import Mods.Base
public meta import Lean.Elab.Command

/-! A `public meta import`: `Mods.Base` runs at compile time, which needs its IR. -/

open Lean Elab Command in
/-- `#base` logs `pub` and `exposed`, as evaluated at compile time. -/
elab "#base" : command => logInfo m!"{pub + exposed}"

#base
