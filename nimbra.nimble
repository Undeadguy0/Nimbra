import std/os

# Package

version = "0.5.0"
author = "Undeadguy"
description = "A CLI framework inspired by Go-Cobra"
license = "MIT"
srcDir = "src"

# Dependencies

requires "nim >= 2.2.10"
requires "results"

task test, "Run the test suite":
  exec "nim c -r --hints:off --nimcache:nimcache/tests -o:tests/all_tests tests/all_tests.nim"

task docs, "Generate the API documentation":
  exec "nim doc --project --index:on --hints:off --path:src --outdir:docs/api src/nimbra.nim"

task examples, "Build the examples":
  let names = [
    "hello",
    "notes",
    "complete",
    "errors",
    "hooks_async",
    "paths",
    "config",
    "simple_calc",
  ]
  for name in names:
    let
      src = "examples" / name / "src" / (name & ".nim")
      outBin = "examples" / name / "src" / name
      cache = "nimcache" / "examples" / name
    exec "nim c --hints:off --nimcache:" & cache & " -o:" & outBin & " " & src
