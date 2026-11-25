module

import Mods.Chain

/-! `Mods.Base`, through `Mods.Chain`'s public import, and a private import of its own. -/

/-- `chain` and `pub`, the latter seen through the chain. -/
public def top : Nat := chain + pub

/-- `exposed` reduces, its body being exposed (private: the import is). -/
theorem exposed_eq : exposed = 3 := rfl
