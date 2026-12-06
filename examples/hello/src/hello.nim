## Demonstrates the smallest explicit Cobra-style CLI: one bool flag,
## one optional positional argument, and a run handler.
##
## Build (from repository root):
##   nim c --path:src examples/hello/src/hello.nim
##
## Run:
##   ./examples/hello/src/hello
##   ./examples/hello/src/hello Ann
##   ./examples/hello/src/hello -l Ann
##   ./examples/hello/src/hello --loud=false Ann
##   ./examples/hello/src/hello --help
##
## Expected output:
##   Hello, world!
##   Hello, Ann!
##   HELLO, ANN!
##   Hello, Ann!

import std/options
import std/strutils
import nimbra

# Top-level so the address stored by addFlag stays valid until executeOrQuit.
# A local in a builder proc would dangle after return (addFlag stores an address).
var loud = false

let cmd = newCommand("hello", help = "Print a greeting.")

# Bool flags take no value: `-l` / `--loud` means true, `--loud=false` is explicit.
cmd.addFlag("loud", loud, short = some('l'), help = "Uppercase the greeting.")

# atMost(1): zero args uses the default name; more than one is a usage error.
cmd.argLimit = atMost(1)

cmd.setRun proc(args: seq[string]) =
  # The default lives in run, not in parsing: absence is a valid user choice.
  let name = if args.len == 0: "world" else: args[0]
  let message = "Hello, " & name & "!"

  # The flag value was written into `loud` during parsing; run just reads it.
  echo(if loud: message.toUpperAscii() else: message)

when isMainModule:
  # Single quit point: prints CLI errors to stderr and exits with their code.
  cmd.executeOrQuit()
