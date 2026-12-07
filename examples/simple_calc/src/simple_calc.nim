## simple_calc — canonical `defineCommand` example.
##
## Demonstrates: a proc signature turned into a CLI command, a required enum flag
## (no default), a short name, positional `args: seq[string]`, `argLimit`, a
## custom error type derived from `CliError`, and `executeOrQuit` as the only
## place that maps a CLI error to stderr + exit code.
##
## Build (from repository root):
##   nim c --path:src examples/simple_calc/src/simple_calc.nim
##
## Run:
##   ./examples/simple_calc/src/simple_calc -o Add 1 2.5
##   ./examples/simple_calc/src/simple_calc --nope 1
##   ./examples/simple_calc/src/simple_calc 1
##   ./examples/simple_calc/src/simple_calc -o Add 12abc
##   ./examples/simple_calc/src/simple_calc 1 -2.5 -o Add
##   ./examples/simple_calc/src/simple_calc --help
##
## Expected output:
##   3.5
##   (errors go to stderr, exit code 1)
##   -1.5
##   (help starts with "Usage:\n  calc [flags]")

import std/parseutils
import nimbra

type
  OperationType = enum
    ## Enum flag values are parsed by name via `fromString(OperationType, raw)`,
    ## so `Add|Min|Mul` are accepted and shown in help automatically.
    Add
    Min
    Mul

  BadNumberError = object of CliError
    ## A domain parse error derived from `CliError` so nimbra reports it as a
    ## normal CLI failure (message to stderr, non-zero exit) instead of crashing.

proc calc(operation {.short: 'o', help: "operation to apply".}: OperationType,
          args: seq[string]) =
  ## `operation` has no default, so `defineCommand` makes `--operation/-o` a
  ## required flag. `args: seq[string]` is the positional sink: every non-flag
  ## token lands here. Other parameter pragmas (`persistent`, `aliases`,
  ## `hidden`, `deprecated`) follow the same "pragma on the signature" pattern.
  var accum =
    case operation
    of Add: 0.0
    of Min: 0.0
    of Mul: 1.0

  for arg in args:
    var val = 0.0
    # Parse the whole token: "12abc" must fail, not silently become 12.
    if arg.len == 0 or parseFloat(arg, val) != arg.len:
      raise newException(BadNumberError, arg & " cannot be parsed into float")
    case operation
    of Add: accum += val
    of Min: accum -= val
    of Mul: accum *= val

  echo $accum

when isMainModule:
  # `defineCommand` expands the proc signature into a real Command value.
  # We keep that value (`mainCmd`) so we can tighten rules the signature cannot
  # express, then execute it.
  defineCommand(calc, mainCmd)
  mainCmd.argLimit = atLeast(1)

  # `executeOrQuit` is the only quit point: it parses, runs, prints CLI errors
  # to stderr, and exits with the command's exit code. Library code should raise
  # `CliError` (or a subtype) instead of calling `quit` directly.
  mainCmd.executeOrQuit()
