## Встроенная completion: скрипты пяти оболочек, команда `completion`,
## резервные имена и мост в `executeCode`.
## Built-in completion: five shell scripts, the `completion` command,
## reserved names, and the bridge into `executeCode`.

import std/options
import std/os
import std/strutils
import std/unittest
import nimbra/commands/command
import nimbra/commands/complete
import nimbra/commands/flag
import ../src/stdconv
import ../src/exceptions

var tempCounter = 0

proc tempPath(tag: string): string =
  inc tempCounter
  getTempDir() / ("nimbra-t5-" & tag & "-" & $getCurrentProcessId() & "-" &
    $tempCounter & ".txt")

proc sampleTree(): Command =
  var
    config = ""
    verbose = false
    port = 0
    secret = false
  result = newCommand("app")
  result.version = "1.2.3"
  result.addFlag(
    "config", config, short = some('c'), persistent = true, help = "config file"
  )
  result.addFlag(
    "verbose", verbose, short = some('v'), aliases = @["talk"], help = "verbose"
  )
  result.addFlag("secret", secret, hidden = true)
  let serve = newCommand("serve", help = "start the server", aliases = @["s"])
  serve.addFlag("port", port, short = some('p'), help = "port to listen on")
  result.add serve
  result.add newCommand("old", deprecated = "use serve")
  result.add newCommand("concealed", hidden = true)

proc childCount(script, needle: string): int =
  var i = 0
  while true:
    let j = script.find(needle, i)
    if j < 0:
      break
    inc result
    i = j + needle.len

proc runCaptured(
    root: Command, args: seq[string]
): tuple[code: int, outText, errText: string] =
  let outPath = tempPath("out")
  let errPath = tempPath("err")
  let outFile = open(outPath, fmWrite)
  let errFile = open(errPath, fmWrite)
  result.code = runCompletionCommand(root, args, outFile, errFile)
  outFile.close()
  errFile.close()
  result.outText = readFile(outPath)
  result.errText = readFile(errPath)
  removeFile(outPath)
  removeFile(errPath)

proc handleCaptured(
    root: Command, tokens: seq[string]
): tuple[handled: bool, code: int, outText, errText: string] =
  let outPath = tempPath("h-out")
  let errPath = tempPath("h-err")
  let outFile = open(outPath, fmWrite)
  let errFile = open(errPath, fmWrite)
  let res = handleReservedCommands(root, tokens, outFile, errFile)
  outFile.close()
  errFile.close()
  result.handled = res.isSome
  if res.isSome:
    result.code = res.get
  result.outText = readFile(outPath)
  result.errText = readFile(errPath)
  removeFile(outPath)
  removeFile(errPath)

proc lastLine(text: string): string =
  let lines = text.strip.splitLines
  if lines.len > 0:
    result = lines[^1]

suite "completion module scripts":
  test "five shells call __complete":
    let root = sampleTree()
    for shell in [shBash, shZsh, shFish, shPwsh, shNushell]:
      check "__complete" in root.completionScript(shell)

  test "string names match enum names":
    let root = sampleTree()
    check root.completionScript("bash") == root.completionScript(shBash)
    check root.completionScript("BASH") == root.completionScript(shBash)
    check root.completionScript("zsh") == root.completionScript(shZsh)
    check root.completionScript("fish") == root.completionScript(shFish)
    check root.completionScript("pwsh") == root.completionScript(shPwsh)
    check root.completionScript("powershell") == root.completionScript(shPwsh)
    check root.completionScript("nu") == root.completionScript(shNushell)
    check root.completionScript("nushell") == root.completionScript(shNushell)

  test "two calls return the same script":
    let root = sampleTree()
    for shell in [shBash, shZsh, shFish, shPwsh, shNushell]:
      check root.completionScript(shell) == root.completionScript(shell)

  test "nushell has externs and flags":
    let script = sampleTree().completionScript(shNushell)
    check "export extern \"app\" [" in script
    check "export extern \"app serve\" [" in script
    check "export extern \"app s\" [" in script
    check "export extern \"app completion\" [" in script
    check "--config(-c): string@" in script
    check "--verbose(-v)" in script
    check "--talk" in script
    check "--port(-p): string@" in script
    check "concealed" notin script
    check "old" notin script
    check "--secret" notin script

  test "a user completion is not added twice":
    let root = newCommand("app")
    root.add newCommand("completion")
    let script = root.completionScript(shNushell)
    check childCount(script, "export extern \"app completion\" [") == 1

  test "names with spaces and quotes stay usable":
    var label = ""
    let root = newCommand("a b")
    let child = newCommand("we\"ird", help = "say \"hi\"")
    child.addFlag("label", label, help = "o'brien")
    root.add child
    for shell in [shBash, shZsh, shFish, shPwsh, shNushell]:
      let script = root.completionScript(shell)
      check script.len > 0
      check "__complete" in script
    check "export extern \"a b we\\\"ird\"" in root.completionScript(shNushell)

  test "empty root name and unknown shell raise CliSettingError":
    expect CliSettingError:
      discard completionScript(newCommand(""), shBash)
    expect CliSettingError:
      discard completionScript(newCommand(""), "zsh")
    expect CliSettingError:
      discard sampleTree().completionScript("tcsh")

suite "runCompletionCommand":
  test "every shell name prints a script":
    let root = sampleTree()
    for name in ["bash", "zsh", "fish", "pwsh", "powershell", "nu", "nushell"]:
      let res = runCaptured(root, @[name])
      check res.code == 0
      check "__complete" in res.outText
      check res.errText.len == 0

  test "--help and -h print short help":
    let root = sampleTree()
    for arg in ["--help", "-h"]:
      let res = runCaptured(root, @[arg])
      check res.code == 0
      check "usage: app completion <bash|zsh|fish|pwsh|nu>" in res.outText
      check res.errText.len == 0

  test "a missing argument is usage":
    let root = sampleTree()
    let res = runCaptured(root, @[])
    check res.code == 2
    check res.outText.len == 0
    check "usage: app completion <bash|zsh|fish|pwsh|nu>" in res.errText

  test "an unknown shell is usage plus the name":
    let root = sampleTree()
    let res = runCaptured(root, @["tcsh"])
    check res.code == 2
    check res.outText.len == 0
    check "usage: app completion <bash|zsh|fish|pwsh|nu>" in res.errText
    check "unknown shell: tcsh" in res.errText

  test "extra arguments are usage":
    let root = sampleTree()
    let res = runCaptured(root, @["bash", "zsh"])
    check res.code == 2
    check res.outText.len == 0
    check "usage: app completion <bash|zsh|fish|pwsh|nu>" in res.errText

suite "handleReservedCommands":
  test "__complete is always handled":
    let root = sampleTree()
    let res = handleCaptured(root, @["__complete", ""])
    check res.handled
    check res.code == 0
    check lastLine(res.outText).startsWith(":")

  test "__complete wins over a user command with that name":
    let root = sampleTree()
    root.add newCommand("__complete")
    let res = handleCaptured(root, @["__complete", ""])
    check res.handled
    check res.code == 0
    check lastLine(res.outText).startsWith(":")

  test "completion prints a script":
    let res = handleCaptured(sampleTree(), @["completion", "bash"])
    check res.handled
    check res.code == 0
    check "__complete" in res.outText

  test "completion may follow persistent flags":
    let root = sampleTree()
    let separated = handleCaptured(root, @["--config", "cfg", "completion", "zsh"])
    check separated.handled
    check separated.code == 0
    check "#compdef app" in separated.outText
    let equals = handleCaptured(root, @["--config=cfg", "completion", "fish"])
    check equals.handled
    check equals.code == 0
    check "__app_complete" in equals.outText

  test "short flags with values are skipped":
    let root = sampleTree()
    let attached = handleCaptured(root, @["-c80", "completion", "bash"])
    check attached.handled
    check attached.code == 0
    let separated = handleCaptured(root, @["-c", "cfg", "completion", "bash"])
    check separated.handled
    check separated.code == 0

  test "a short bool cluster is skipped":
    var
      all = false
      brief = false
      dry = false
    let root = newCommand("app")
    root.addFlag("all", all, short = some('a'))
    root.addFlag("brief", brief, short = some('b'))
    root.addFlag("dry", dry, short = some('d'))
    let res = handleCaptured(root, @["-abd", "completion", "bash"])
    check res.handled
    check res.code == 0

  test "a flag value may be the word completion":
    let res = handleCaptured(sampleTree(), @["--config", "completion", "bash"])
    check not res.handled

  test "a user completion overrides the built-in one":
    let root = sampleTree()
    root.add newCommand("completion")
    let res = handleCaptured(root, @["completion", "bash"])
    check not res.handled

  test "a user completion through an alias also overrides":
    let root = sampleTree()
    root.add newCommand("done", aliases = @["completion"])
    let res = handleCaptured(root, @["completion", "bash"])
    check not res.handled

  test "double dash stops the search":
    let res = handleCaptured(sampleTree(), @["--", "completion", "bash"])
    check not res.handled

  test "help and version win over completion":
    let root = sampleTree()
    for token in ["--help", "-h", "--version", "-V"]:
      let res = handleCaptured(root, @[token, "completion", "bash"])
      check not res.handled

  test "an unknown flag stops the search":
    let root = sampleTree()
    let res = handleCaptured(root, @["--nope", "completion", "bash"])
    check not res.handled
    let short = handleCaptured(root, @["-z", "completion", "bash"])
    check not short.handled

  test "another command is left to normal execution":
    let res = handleCaptured(sampleTree(), @["serve", "completion", "bash"])
    check not res.handled

  test "no tokens is not handled":
    let res = handleCaptured(sampleTree(), @[])
    check not res.handled

suite "executeCode bridge":
  test "completion prints a script and does not run":
    var
      config = ""
      required = ""
      ran = 0
    let root = newCommand("app")
    root.addFlag("config", config, short = some('c'), persistent = true)
    root.addFlag("required", required, required = true)
    root.setRun proc(args: seq[string]) =
      inc ran
    let outPath = tempPath("exec-out")
    let errPath = tempPath("exec-err")
    let outFile = open(outPath, fmWrite)
    let errFile = open(errPath, fmWrite)
    root.out = outFile
    root.err = errFile
    let code = root.executeCode(@["completion", "bash"])
    outFile.close()
    errFile.close()
    let text = readFile(outPath)
    removeFile(outPath)
    removeFile(errPath)
    check code == 0
    check ran == 0
    check "__complete" in text
