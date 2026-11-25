module

import all Mods.Base

/-! `import all` reads `Mods.Base`'s private declarations. -/

/-- `Mods.Base`'s private value, read through `import all`. -/
public def viaAll : Nat := priv
