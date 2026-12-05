import std/asyncdispatch
import std/options
import std/os
import std/osproc
import std/strutils
import std/unittest
import results
import nimbra

var
  seenPort = 0
  seenVerbose = false
  seenTags: seq[string]
  seenHost = ""

proc greet(name: string, times: int = 2, loud: bool, args: seq[string]) =
  check name == "ann"
  check times == 2
  check loud
  check args == @["x"]

proc greetR(name: string): Result[void, string] =
  if name == "bad":
    return err("nope")
  ok()

proc tagged(
    port {.short: 'p', help: "listen".}: int = 8080, args: seq[string]
) {.help: "serve files".} =
  seenPort = port
  check args.len == 0

proc prefer(verbose: bool = true) =
  seenVerbose = verbose

proc collect(tags: seq[string], host: Option[string], args: seq[string]) =
  seenTags = tags
  if host.isSome:
    seenHost = host.get
  else:
    seenHost = "none"

var
  loudSeen = true
  hostSeen = ""
  answerHit = 0
  midLeft = ""
  midArgs: seq[string]
  midRight = 0
  tagsDefault: seq[string]
  numsSeen: seq[int]

proc justLoud(loud: bool) =
  loudSeen = loud

proc shout(loud {.short: 'l'.}: bool) =
  loudSeen = loud

proc withHost(host: Option[string] = some("localhost")) =
  hostSeen = if host.isSome: host.get else: "none"

proc answer(name: string): int =
  answerHit = 7
  42

proc between(left: string, args: seq[string], right: int) =
  midLeft = left
  midArgs = args
  midRight = right

proc tagsDef(tags: seq[string] = @["d"]) =
  tagsDefault = tags

proc nums(ns: seq[int]) =
  numsSeen = ns

var onlySeen: seq[string]

proc onlyParts(only {.sep: ','.}: seq[string]) =
  onlySeen = only

suite "defineCommand":
  test "flags, default, bool and required name":
    defineCommand(greet, app)
    check app.name == "greet"
    check app.tryExecute(@["--name", "ann", "--loud", "x"]).isOk
    check app.tryExecute(@["--loud"]).error of MissingFlagError

  test "procedure with Result":
    defineCommand(greetR, appR)
    check appR.tryExecute(@["--name", "a"]).isOk
    check appR.tryExecute(@["--name", "bad"]).error.msg == "nope"

  test "pragma short and help, default in signature":
    defineCommand(tagged, srv)
    check srv.help == "serve files"
    check srv.tryExecute(@["-p", "9"]).isOk
    check seenPort == 9
    check srv.tryExecute(@[]).isOk
    check seenPort == 8080

  test "bool with default and seq repeat":
    defineCommand(prefer, tool)
    check tool.tryExecute(@[]).isOk
    check seenVerbose
    check tool.tryExecute(@["--verbose=false"]).isOk
    check seenVerbose == false

    defineCommand(collect, box)
    check box.tryExecute(@["--tags", "a", "--tags", "b", "--host", "h"]).isOk
    check seenTags == @["a", "b"]
    check seenHost == "h"
    let missingHost = box.tryExecute(@["--tags", "a"])
    check missingHost.isOk
    check seenHost == "none"

  test "bool without default, Option with default, seq and int return":
    defineCommand(justLoud, loudCmd)
    check loudCmd.tryExecute(@[]).isOk
    check loudSeen == false
    check loudCmd.tryExecute(@["--loud"]).isOk
    check loudSeen
    check loudCmd.tryExecute(@["--loud=no"]).isOk
    check loudSeen == false

    defineCommand(shout, shoutCmd)
    check shoutCmd.tryExecute(@["-l"]).isOk
    check loudSeen

    defineCommand(withHost, hostCmd)
    check hostCmd.tryExecute(@[]).isOk
    check hostSeen == "localhost"
    check hostCmd.tryExecute(@["--host="]).isOk
    check hostSeen == ""
    check hostCmd.tryExecute(@["--host", "box"]).isOk
    check hostSeen == "box"

    defineCommand(tagsDef, tagsCmd)
    check tagsCmd.tryExecute(@[]).isOk
    check tagsDefault == @["d"]

    defineCommand(nums, numsCmd)
    check numsCmd.tryExecute(@["--ns", "1", "--ns", "2"]).isOk
    check numsSeen == @[1, 2]
    check numsCmd.tryExecute(@[]).error of MissingFlagError

    defineCommand(answer, answerCmd)
    check answerCmd.tryExecute(@["--name", "a"]).isOk
    check answerHit == 7
    check answerCmd.tryExecute(@[]).error of MissingFlagError

    defineCommand(between, midCmd)
    check midCmd.tryExecute(@["--left", "L", "--right", "3", "p"]).isOk
    check midLeft == "L"
    check midArgs == @["p"]
    check midRight == 3

  test "sep pragma splits a list flag":
    defineCommand(onlyParts, onlyCmd)
    check onlyCmd.tryExecute(@["--only", "a,b", "--only=c"]).isOk
    check onlySeen == @["a", "b", "c"]

proc calcInt(name: string): Result[int, string] =
  if name == "bad":
    return err("nope")
  ok(7)

proc calcText(name: string): Result[string, string] =
  if name == "bad":
    return err("lost")
  ok("kept")

proc serve() {.aliases: ["s", "srv"], help: "start the server".} =
  discard

proc serveOne() {.aliases: "s", help: "one alias".} =
  discard

proc serveNone() {.aliases: [], help: "no alias".} =
  discard

proc documented(
    port: int = 1
) {.help: "start", epilog: "Exit codes: 0 ok, 1 error", argsHint: "<port>".} =
  discard

proc concealedCmd() {.hidden, help: "quiet".} =
  discard

var concealedToken = ""

proc concealedFlag(token {.hidden.}: string) =
  concealedToken = token

proc retiredProc() {.deprecated: "use fresh".} =
  discard

var legacySeen = false

proc withLegacy(legacy {.deprecated: "use --new".}: bool) =
  legacySeen = legacy

var
  persistVerbose = false
  persistTags: seq[string]
  persistHost = ""

proc withPersistent(
    verbose {.persistent.}: bool,
    tags {.persistent.}: seq[string],
    host {.persistent.}: Option[string],
) =
  persistVerbose = verbose
  persistTags = tags
  if host.isSome:
    persistHost = host.get
  else:
    persistHost = "none"

suite "defineCommand parity":
  test "Result[int] raises Err and does not use Ok as the exit code":
    defineCommand(calcInt, calcCmd)
    check calcCmd.tryExecute(@["--name", "a"]).isOk
    check calcCmd.tryExecuteCode(@["--name", "a"]).get == 0
    check calcCmd.tryExecute(@["--name", "bad"]).error.msg == "nope"

  test "Result[string] does not drop Err":
    defineCommand(calcText, textCmd)
    check textCmd.tryExecute(@["--name", "a"]).isOk
    check textCmd.tryExecute(@["--name", "bad"]).error.msg == "lost"

  test "aliases list, string, and empty list":
    defineCommand(serve, serveCmd)
    let root = newCommand("app")
    root.add serveCmd
    check "serve, s, srv  start the server" in root.helpText()
    check root.tryExecute(@["serve"]).isOk
    check root.tryExecute(@["s"]).isOk
    check root.tryExecute(@["srv"]).isOk

    defineCommand(serveOne, oneCmd)
    let oneRoot = newCommand("app")
    oneRoot.add oneCmd
    check oneRoot.tryExecute(@["s"]).isOk
    check "serveOne, s  one alias" in oneRoot.helpText()

    defineCommand(serveNone, noneCmd)
    check noneCmd.helpText() ==
      "no alias\n\nUsage:\n  serveNone [flags]\n\nFlags:\n  -h, --help  show this help\n"

  test "empty alias and duplicate alias do not compile":
    check not compiles(
      block:
        proc bad() {.aliases: [""].} = discard
        defineCommand(bad, badCmd)
    )
    check not compiles(
      block:
        proc bad() {.aliases: ["a", "a"].} = discard
        defineCommand(bad, badCmd)
    )

  test "persistent flag is visible on a child added afterwards":
    defineCommand(withPersistent, app)
    let child = newCommand("child")
    child.setRun proc(args: seq[string]) = discard
    app.add child
    check app.tryExecute(@["--verbose", "--tags", "a", "--host", "box"]).isOk
    check persistVerbose
    check persistTags == @["a"]
    check persistHost == "box"
    let childParsed = app.parse(@["child", "--verbose=false", "--tags", "b", "--host", "other"])
    check childParsed.changed("verbose")
    check childParsed.changed("tags")
    check childParsed.changed("host")
    check "Global Flags:" in app.helpText(@["child"])

  test "async procedures are rejected at compile time":
    check not compiles(
      block:
        proc badAsync() {.async.} =
          discard
        defineCommand(badAsync, badCmd)
    )
    check not compiles(
      block:
        proc badFuture(): Future[void] =
          let pending = newFuture[void]()
          complete(pending)
          pending
        defineCommand(badFuture, badCmd)
    )
    check not compiles(
      block:
        proc badInt(): Future[int] =
          let pending = newFuture[int]()
          complete(pending, 1)
          pending
        defineCommand(badInt, badCmd)
    )
    check not compiles(
      block:
        proc badNested(): Future[Result[void, string]] =
          let pending = newFuture[Result[void, string]]()
          complete(pending, ok())
          pending
        defineCommand(badNested, badCmd)
    )

  test "async rejection tells the caller to use setRun":
    let
      dir = getTempDir() / "nimbra-async-reject"
      file = dir / "bad.nim"
      src = currentSourcePath().parentDir.parentDir / "src"
    createDir(dir)
    writeFile(file, """
import nimbra
import std/asyncdispatch
proc badAsync() {.async.} = discard
defineCommand(badAsync, badCmd)
""")
    let (output, code) = execCmdEx(quoteShellCommand([
      getCurrentCompilerExe(), "check", "--hints:off", "--path:" & src, file,
    ]))
    check code != 0
    check "setRun" in output

  test "epilog and argsHint land in help":
    defineCommand(documented, docCmd)
    check docCmd.helpText() ==
      "start\n\nUsage:\n  documented [flags] <port>\n\nFlags:\n      --port <int>  (default: 1)\n  -h, --help        show this help\n\nExit codes: 0 ok, 1 error\n"

  test "hidden pragma hides the command and the flag":
    defineCommand(concealedCmd, quiet)
    check quiet.hidden
    let root = newCommand("app")
    root.add quiet
    check "concealedCmd" notin root.helpText()
    check "Commands:" notin root.helpText()
    check root.tryExecute(@["concealedCmd"]).isOk
    defineCommand(concealedFlag, flagCmd)
    check "--token" notin flagCmd.helpText()
    check flagCmd.tryExecute(@["--token", "xyz"]).isOk
    check concealedToken == "xyz"

  test "deprecated pragma hides the command and the flag":
    {.warning[Deprecated]: off.}
    defineCommand(retiredProc, retiredCmd)
    check retiredCmd.deprecated == "use fresh"
    let root = newCommand("app")
    root.add retiredCmd
    check "retiredProc" notin root.helpText()
    let path = getTempDir() / "nimbra-dep-define.txt"
    let f = open(path, fmWrite)
    root.err = f
    check root.tryExecute(@["retiredProc"]).isOk
    defineCommand(withLegacy, legCmd)
    legCmd.err = f
    check "--legacy" notin legCmd.helpText()
    check legCmd.tryExecute(@["--legacy"]).isOk
    check legacySeen
    f.flushFile()
    f.close()
    let notes = readFile(path)
    check "Command \"retiredProc\" is deprecated: use fresh" in notes
    check "Flag --legacy is deprecated: use --new" in notes
    removeFile(path)

  test "an empty deprecated message does not compile":
    check not compiles(
      block:
        proc bad() {.deprecated: "".} = discard
        defineCommand(bad, badCmd)
    )
    check not compiles(
      block:
        proc bad(x {.deprecated: "".}: int) = discard
        defineCommand(bad, badCmd)
    )
