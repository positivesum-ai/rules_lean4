/-
The axioms modules' declarations rest on, against a list of those allowed: what
`lean_proof_test` runs after leanchecker, compiled (`//lean:axioms`).

    axioms <file of the allowed axioms, one a line> <module>...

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

/-- The constants that name one another, if `c` is one: an inductive block's types and their
constructors. Nothing else in a kernel environment is cyclic (a recursor only points in). -/
def block? (env : Kernel.Environment) (c : Name) : Option (List Name) :=
  let types? := match env.find? c with
    | some (.inductInfo v) => some v.all
    | some (.ctorInfo v) => match env.find? v.induct with
      | some (.inductInfo i) => some i.all
      | _ => none
    | _ => none
  types?.map (·.flatMap fun t => match env.find? t with
    | some (.inductInfo i) => t :: i.ctors
    | _ => [t])

/-- Adds to the state's axioms those `c` rests on: itself if it is one, and those of every
constant its type and value name. As Lean's `CollectAxioms.collect`, without the axioms
recorded for imported declarations. -/
partial def collect (env : Kernel.Environment) (c : Name) : StateM State Unit := do
  let s ← get
  if let some found := s.seen[c]? then
    set { s with axioms := found.foldl (·.insert ·) s.axioms }
    return
  -- A cycle is one inductive block: it is walked whole, and every member given the block's
  -- axioms, so nothing is recorded half-walked.
  let members := (block? env c).getD [c]
  set { s with axioms := {}, seen := members.foldl (·.insert · #[]) s.seen }
  let expr (e : Expr) : StateM State Unit := e.getUsedConstants.forM (collect env)
  for m in members do
    match env.find? m with
    | some (.axiomInfo v) =>
      modify fun s => { s with axioms := s.axioms.insert m }
      expr v.type
    | some (.defnInfo v) => expr v.type *> expr v.value
    | some (.thmInfo v) => expr v.type *> expr v.value
    | some (.opaqueInfo v) => expr v.type *> expr v.value
    | some (.ctorInfo v) => expr v.type
    | some (.recInfo v) => expr v.type
    | some (.inductInfo v) => expr v.type
    | some (.quotInfo _) | none => pure ()
  let found := (← get).axioms.toArray.qsort Name.lt
  modify fun t => { t with
    seen := members.foldl (·.insert · found) t.seen
    axioms := found.foldl (·.insert ·) s.axioms }

/-- A declaration's name as its author wrote it: a private one without its module's prefix. -/
def userName (n : Name) : Name :=
  (privateToUserName? n).getD n

/-- Whether `a` is an axiom `native_decide` declared: one for each use, named by Lean under
the declaration (`foo._native.native_decide.ax_1_1`). -/
def isNativeDecide (a : Name) : Bool :=
  let cs := a.components
  (cs.zip (cs.drop 1)).contains (`_native, `native_decide)

/-- The axioms allowed: those named, and with `native_decide` any that tactic declared. -/
structure Allowed where
  /-- The axioms allowed by name. -/
  names : List Name
  /-- Whether `native_decide`'s are. -/
  nativeDecide : Bool

/-- Reads the allowed axioms, one a line; the line `native_decide` is that tactic's. -/
def Allowed.read (file : System.FilePath) : IO Allowed := do
  let lines := ((← IO.FS.readFile file).splitOn "\n").map (·.trimAscii.toString) |>.filter (· != "")
  return { names := (lines.filter (· != "native_decide")).map String.toName
           nativeDecide := lines.contains "native_decide" }

/-- Whether an axiom is allowed: a private one by the name its author wrote. -/
def Allowed.allows (allowed : Allowed) (a : Name) : Bool :=
  allowed.names.contains (userName a) || (allowed.nativeDecide && isNativeDecide a)

/-- The allowed axioms, as the failure names them. -/
def Allowed.describe (allowed : Allowed) : String :=
  let names := allowed.names.map toString ++ if allowed.nativeDecide then ["native_decide's"] else []
  if names.isEmpty then "none" else ", ".intercalate names

/-- Checks the modules, imported together, and returns whether every declaration of theirs
rests on the allowed axioms alone. Prints, for each module, that it does, or the declarations
that do not with the axioms they rest on. -/
def check (allowed : Allowed) (modules : List Name) : IO Bool := do
  -- Every part of every module, whatever the module system would hide: a theorem's proof is
  -- in its module's private part.
  let env ← importModules (modules.toArray.map ({ module := · })) {} (level := .private)
  let kenv := env.toKernelEnv
  let mut state : State := {}
  let mut passed := true
  for module in modules do
    let some idx := env.getModuleIdx? module
      | throw <| IO.userError s!"{module} was not imported"
    let decls := kenv.constants.map₁.fold (init := #[]) fun decls name _ =>
      if env.getModuleIdxFor? name == some idx then decls.push name else decls
    let mut found : Array (Name × Array Name) := #[]
    for decl in decls.qsort Name.lt do
      let ((), s) := (collect kenv decl).run { state with axioms := {} }
      state := s
      let bad := (s.seen[decl]?.getD #[]).filter (!allowed.allows ·)
      unless bad.isEmpty do found := found.push (userName decl, bad)
    if found.isEmpty then
      let decl := if decls.size == 1 then "declaration" else "declarations"
      IO.println s!"axioms of {module}: {decls.size} {decl}, all on the axioms allowed"
      continue
    passed := false
    -- Name what a person wrote. What Lean generated for a declaration (an inductive's
    -- constructors and recursors, `noConfusion`, `_sizeOf_1`, a definition's `match_1`) is
    -- named under it and rests on what it rests on, so the one line says it.
    let names : NameSet := found.foldl (·.insert ·.1) {}
    let under (n : Name) : Bool := Id.run do
      let mut p := n.getPrefix
      while !p.isAnonymous do
        if names.contains p then return true
        p := p.getPrefix
      return false
    let shown := found.filter fun (n, _) => !(n.isInternalDetail || under n)
    let shown := if shown.isEmpty then found else shown
    let (decl, rest) := if found.size == 1 then ("declaration", "rests") else ("declarations", "rest")
    IO.eprintln s!"{module}: {found.size} {decl} {rest} on axioms that are not allowed:"
    for (n, bad) in shown do
      let axioms := bad.toList.map fun a =>
        if a == ``sorryAx then "sorryAx (a `sorry`)" else toString (userName a)
      IO.eprintln s!"  {n}: {", ".intercalate axioms}"
    if shown.size < found.size then
      IO.eprintln s!"  and {found.size - shown.size} more, generated by Lean or named under these"
  return passed

end Axioms

/-- Checks each module's declarations, and returns 1 if any rests on an axiom not allowed. -/
def main (args : List String) : IO UInt32 := do
  let file :: modules := args
    | throw <| IO.userError "usage: axioms <file of the allowed axioms> <module>..."
  let allowed ← Axioms.Allowed.read file
  initSearchPath (← findSysroot)
  try
    if ← Axioms.check allowed (modules.map String.toName) then return 0
  catch e =>
    -- One test's modules need not import together (two executables' `main`, say): then each
    -- is checked in a process of its own, as leanchecker is run. Each says what it found,
    -- and what else the import could have failed on.
    if modules.length < 2 then throw e
    let mut code := 0
    for module in modules do
      let child ← IO.Process.spawn { cmd := (← IO.appPath).toString, args := #[file, module] }
      if (← child.wait) != 0 then code := 1
    return code
  IO.eprintln s!"Allowed (lean_proof_test's `axioms`): {allowed.describe}."
  return 1
