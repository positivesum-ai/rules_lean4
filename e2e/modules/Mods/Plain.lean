/- A plain file's header, as Lean reads it: a block comment closed by dashes --/
import
  Mods.Top -- an import across lines
import /- a comment between -/ Mods.All

/-! A plain (non-module) file, importing module-system ones: it reads all their parts. -/

/-- The modules' values together. -/
def total : Nat := top + viaAll
