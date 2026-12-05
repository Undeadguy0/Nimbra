## Подсказки «did you mean» для команд и длинных флагов.
## "did you mean" hints for commands and long flags.

import std/options
import std/strutils
import std/unittest
import results
import nimbra

suite "suggest":
  test "levenshtein on classic pairs":
    check levenshtein("kitten", "sitting") == 3
    check levenshtein("", "") == 0
    check levenshtein("", "abc") == 3
    check levenshtein("same", "same") == 0

  test "a near command and a near flag":
    check suggest("serv", @["serve", "status"]) == @["serve"]
    check suggest("verbos", @["verbose", "version"]) == @["verbose"]

  test "garbage has no hint":
    check suggest("xyz", @["serve"]) == newSeq[string]()

  test "limit is three and closer names come first":
    let got = suggest("a", @["ab", "b", "abc", "zzzz", "aa"])
    check got == @["ab", "b", "aa"]

  test "a prefix of length two counts":
    check suggest("ser", @["serve", "status"]) == @["serve"]
    check suggest("st", @["serve", "status"]) == @["status"]

suite "did you mean":
  test "an unknown command names the closest command":
    let root = newCommand("app")
    root.add newCommand("serve")
    root.add newCommand("status")
    let failed = root.tryExecute(@["serv"])
    check failed.error of UnknownCommandError
    check "did you mean: serve?" in $failed.error
    check (ref UnknownCommandError)(failed.error).suggestions == @["serve"]

  test "an alias typo suggests the canonical command":
    let root = newCommand("app")
    root.add newCommand("serve", aliases = @["start"])
    let failed = root.tryExecute(@["star"])
    check "did you mean: serve?" in $failed.error
    check "did you mean: start?" notin $failed.error

  test "an unknown long flag names the closest flag":
    var verbose = false
    let root = newCommand("app")
    root.addFlag("verbose", verbose)
    root.setRun proc(args: seq[string]) = discard
    let failed = root.tryExecute(@["--verbos"])
    check failed.error of ParsingFlagError
    check "did you mean: --verbose?" in $failed.error

  test "a flag alias typo suggests the canonical flag":
    var verbose = false
    let root = newCommand("app")
    root.addFlag("verbose", verbose, aliases = @["talk"])
    root.setRun proc(args: seq[string]) = discard
    let failed = root.tryExecute(@["--tak"])
    check "did you mean: --verbose?" in $failed.error
    check "did you mean: --talk?" notin $failed.error

  test "an unknown short flag has no hint":
    var verbose = false
    let root = newCommand("app")
    root.addFlag("verbose", verbose, short = 'v'.some)
    root.setRun proc(args: seq[string]) = discard
    let failed = root.tryExecute(@["-z"])
    check "did you mean" notin $failed.error

  test "a bad flag value has no hint":
    var port = 0
    let root = newCommand("app")
    root.addFlag("port", port)
    root.addFlag("verbose", port)
    root.setRun proc(args: seq[string]) = discard
    let failed = root.tryExecute(@["--port", "nope"])
    check failed.error of ParsingFlagError
    check "did you mean" notin $failed.error

  test "unrelated words stay a plain unknown command":
    let root = newCommand("app")
    root.add newCommand("serve")
    let failed = root.tryExecute(@["xyz"])
    check "did you mean" notin $failed.error
    check "available: serve" in $failed.error
