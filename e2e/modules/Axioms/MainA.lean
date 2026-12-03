module

/-! One of two executables' `main` modules in a directory: they cannot be imported together. -/

/-- An executable's `main`. -/
public def main : IO Unit := IO.println "a"
