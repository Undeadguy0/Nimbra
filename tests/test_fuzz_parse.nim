## Случайный argv с фиксированным seed и инварианты разбора.
## Random argv with a fixed seed, and parse invariants.

import std/options
import std/os
import std/random
import std/unittest
import nimbra

const pool = [
  "--verbose", "--verbose=false", "--verbose=true", "--verbose=",
  "-v", "-v=false", "--count", "--count=3", "--count=", "-n", "-n3", "-n=3",
  "--", "-", "-4", "-1.5", "1", "", "serve", "s", "nope",
  "--nope", "-z", "привет", "--verbose=nope", "file",
]

var
  fuzzVerbose = false
  fuzzCount = 0
  fuzzPort = 0
  fuzzSink: File

proc namesOf(parsed: Parsed): seq[string] =
  for cmd in parsed.path:
    result.add cmd.name

proc attempt(root: Command, tokens: seq[string]): tuple[ok: bool, path, changed: seq[string]] =
  try:
    let parsed = root.parse(tokens)
    (true, namesOf(parsed), parsed.changedNames)
  except CliError:
    (false, @[], @[])

proc fuzzRoot(): Command =
  result = newCommand("app")
  result.addFlag("verbose", fuzzVerbose, short = some('v'))
  result.addFlag("count", fuzzCount, short = some('n'))
  let serve = newCommand("serve", aliases = @["s"])
  serve.addFlag("port", fuzzPort, short = some('p'))
  serve.setRun proc(args: seq[string]) = discard
  result.add serve
  result.setRun proc(args: seq[string]) = discard
  fuzzSink = open(getTempDir() / "nimbra-fuzz-sink", fmWrite)
  result.out = fuzzSink
  result.err = fuzzSink

suite "parse invariants":
  test "-- ends flag parsing":
    var verbose = false
    let root = newCommand("app")
    root.addFlag("verbose", verbose, short = some('v'))
    let parsed = root.parse(@["--", "--verbose", "-v"])
    check verbose == false
    check parsed.args == @["--verbose", "-v"]
    check parsed.changedNames.len == 0

  test "equals and the next word set the same scalar":
    var
      left = 0
      right = 0
    let
      a = newCommand("app")
      b = newCommand("app")
    a.addFlag("count", left)
    b.addFlag("count", right)
    discard a.parse(@["--count=5"])
    discard b.parse(@["--count", "5"])
    check left == right
    check left == 5
    check a.parse(@["--count=5"]).changedNames == b.parse(@["--count", "5"]).changedNames

  test "a short cluster matches the separate flags":
    var
      v1 = false
      x1 = false
      v2 = false
      x2 = false
    let
      a = newCommand("app")
      b = newCommand("app")
    a.addFlag("verbose", v1, short = some('v'))
    a.addFlag("extra", x1, short = some('x'))
    b.addFlag("verbose", v2, short = some('v'))
    b.addFlag("extra", x2, short = some('x'))
    let clustered = a.parse(@["-vx", "file"])
    let split = b.parse(@["-v", "-x", "file"])
    check v1 == v2
    check x1 == x2
    check clustered.args == split.args
    check clustered.changedNames == split.changedNames

  test "a negative number is positional until that digit is a flag":
    var verbose = false
    let plain = newCommand("app")
    plain.addFlag("verbose", verbose, short = some('v'))
    check plain.parse(@["-4", "-1.5"]).args == @["-4", "-1.5"]
    check verbose == false
    var four = false
    let digit = newCommand("app")
    digit.addFlag("four", four, short = some('4'))
    let parsed = digit.parse(@["-4"])
    check four
    check parsed.args.len == 0

suite "fuzz parse":
  test "a fixed seed repeats and stays inside CliError":
    let root = fuzzRoot()
    var rng = initRand(20260512)
    for n in 0 ..< 80:
      var tokens: seq[string]
      for i in 1 .. rng.rand(12):
        tokens.add pool[rng.rand(pool.high)]
      let first = attempt(root, tokens)
      let second = attempt(root, tokens)
      check first == second
      try:
        discard root.tryExecute(tokens)
      except CatchableError as e:
        checkpoint("tokens " & $tokens & " / " & e.msg)
        check e of CliError
    if fuzzSink != nil:
      close(fuzzSink)
