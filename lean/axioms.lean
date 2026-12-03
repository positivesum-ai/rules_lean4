/-
The axioms modules' declarations rest on, against a list of those allowed: what
`lean_proof_test` runs after leanchecker, with `lean --run`.

    lean --run axioms.lean <allowed axioms, comma-separated> <module>...

The kernel accepts a proof that rests on any axiom, `sorryAx` (what a `sorry` elaborates to)
among them, so replaying a module says nothing of which it uses. This walks each
declaration's type and value, and those of every constant they name, through imports too,
and fails on an axiom that is not allowed. It reads the declarations themselves, never the
axioms an `.olean` records for them.
-/
import Lean.Environment
import Lean.Util.Path

open Lean

namespace Axioms

/-- Each constant visited, with the axioms it rests on (sorted), and those of the constant
being visited. -/
structure State where
  /-- The axioms of the constants visited. -/
  seen : Std.HashMap Name (Array Name) := {}
  /-- The axioms found so far for the constant being visited. -/
  axioms : NameSet := {}

/-- Adds to the state's axioms those `c` rests on: itself if it is one, and those of every
constant its type and value name. As Lean's `CollectAxioms.collect`, without the axioms
recorded for imported declarations. -/
partial def collect (env : Kernel.Environment) (c : Name) : StateM State Unit := do
  let s ← get
  if let some found := s.seen[c]? then
    set { s with axioms := found.foldl (·.insert ·) s.axioms }
    return
  -- Its own axioms apart, and itself seen, which ends a cycle (an inductive and its
  -- constructors).
  set { s with axioms := {}, seen := s.seen.insert c #[] }
  let expr (e : Expr) : StateM State Unit := e.getUsedConstants.forM (collect env)
  match env.find? c with
  | some (.axiomInfo v) =>
    modify fun s => { s with axioms := s.axioms.insert c }
    expr v.type
  | some (.defnInfo v) => expr v.type *> expr v.value
  | some (.thmInfo v) => expr v.type *> expr v.value
  | some (.opaqueInfo v) => expr v.type *> expr v.value
  | some (.ctorInfo v) => expr v.type
  | some (.recInfo v) => expr v.type
  | some (.inductInfo v) => expr v.type *> v.ctors.forM (collect env)
  | some (.quotInfo _) | none => pure ()
  let found := (← get).axioms.toArray.qsort Name.lt
  modify fun t => { t with
    seen := t.seen.insert c found
    axioms := found.foldl (·.insert ·) s.axioms }

/-- A declaration's name as its author wrote it: a private one without its module's prefix. -/
def userName (n : Name) : Name :=
  (privateToUserName? n).getD n

end Axioms

/-- Checks each module's declarations, and returns 1 if any rests on an axiom not allowed. -/
unsafe def main (args : List String) : IO UInt32 := do
  let allowed :: modules := args
    | throw <| IO.userError "usage: lean --run axioms.lean <allowed,axioms> <module>..."
  let allowed := (allowed.splitOn ",").filter (· != "") |>.map String.toName
  let modules := modules.map String.toName
  initSearchPath (← findSysroot)
  -- Every part of every module, whatever the module system would hide: a theorem's proof is
  -- in its module's private part.
  let env ← importModules (modules.toArray.map ({ module := · })) {} (level := .private)
  let kenv := env.toKernelEnv
  let mut state : Axioms.State := {}
  let mut failed := false
  for module in modules do
    let some idx := env.getModuleIdx? module
      | throw <| IO.userError s!"{module} was not imported"
    let decls := kenv.constants.map₁.fold (init := #[]) fun decls name _ =>
      if env.getModuleIdxFor? name == some idx then decls.push name else decls
    let mut found : Array (Name × Array Name) := #[]
    for decl in decls.qsort Name.lt do
      let ((), s) := (Axioms.collect kenv decl).run { state with axioms := {} }
      state := s
      let bad := (s.seen[decl]?.getD #[]).filter (!allowed.contains ·)
      unless bad.isEmpty do found := found.push (decl, bad)
    if found.isEmpty then
      IO.println s!"axioms of {module}: {decls.size} declarations, all on the axioms allowed"
    else
      failed := true
      IO.eprintln s!"{module}: {found.size} of its declarations rest on axioms that are not allowed:"
      for (decl, bad) in found do
        let names := bad.toList.map fun a =>
          if a == ``sorryAx then "sorryAx (a `sorry`)" else toString a
        IO.eprintln s!"  {Axioms.userName decl}: {", ".intercalate names}"
  if failed then
    let list := if allowed.isEmpty then "none" else ", ".intercalate (allowed.map toString)
    IO.eprintln s!"Allowed (lean_proof_test's `axioms`): {list}."
    return 1
  return 0
