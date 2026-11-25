import Mods.Top
import Mods.All

/-! A plain (non-module) file, importing module-system ones: it reads all their parts. -/

/-- The modules' values together. -/
def total : Nat := top + viaAll
