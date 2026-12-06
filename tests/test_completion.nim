## Динамический completion на реальном дереве фикстуры.
## Dynamic completion over the real fixture tree.
##
## Статические проверки сгенерированных скриптов удалены: скрипты не знают
## дерева и спрашивают `demo __complete`. Здесь проверяется протокол.
## The old static script assertions are gone: scripts know no tree and ask
## `demo __complete`. This module checks the protocol.

import std/os
import std/strutils
import std/unittest
import ../src/nimbra
import ../src/commands/completion_protocol
import ./completion_demo_app

proc hasValue(r: CompletionResult, value: string): bool =
  for item in r.items:
    if item.value == value:
      return true

proc descriptionOf(r: CompletionResult, value: string): string =
  for item in r.items:
    if item.value == value:
      return item.description

proc valueList(r: CompletionResult): seq[string] =
  for item in r.items:
    result.add item.value

var tempCounter = 0

proc tempPath(tag: string): string =
  inc tempCounter
  getTempDir() / ("nimbra-dynamic-" & tag & "-" & $getCurrentProcessId() & "-" &
    $tempCounter & ".txt")

proc render(r: CompletionResult): string =
  let path = tempPath("out")
  let f = open(path, fmWrite)
  writeCompletion(r, f)
  f.close()
  result = readFile(path)
  removeFile(path)

proc runCaptured(
    root: Command, words: seq[string]
): tuple[stdoutText, stderrText: string, code: int] =
  let outPath = tempPath("stdout")
  let errPath = tempPath("stderr")
  let outFile = open(outPath, fmWrite)
  let errFile = open(errPath, fmWrite)
  result.code = runComplete(root, words, outFile, errFile)
  outFile.close()
  errFile.close()
  result.stdoutText = readFile(outPath)
  result.stderrText = readFile(errPath)
  removeFile(outPath)
  removeFile(errPath)

suite "dynamic completion: tree":
  test "commands and aliases use the first line of help":
    let root = buildDemoRoot()
    let r = completeForContext(root, @[""])
    check r.items.contains(completion("preset", "select a preset"))
    check r.items.contains(completion("deploy", "deploy a release"))
    check r.items.contains(completion("d", "deploy a release"))
    check r.items.contains(completion("checkout", "switch branches"))
    check cdNoFileComp in r.directives

  test "empty words mean one empty current word":
    let root = buildDemoRoot()
    let empty = completeForContext(root, @[])
    let blank = completeForContext(root, @[""])
    check valueList(empty) == valueList(blank)
    check empty.directives == blank.directives

  test "root flag names include the automatic help and version":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["--"])
    check valueList(r) == @["--help", "-h", "--version", "-V"]
    check cdNoFileComp in r.directives

  test "command flags, aliases, shorts and auto help":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "--"])
    check valueList(r) == @["--env", "-e", "--force", "-f", "--help", "-h"]
    check not hasValue(r, "--version")
    check cdNoFileComp in r.directives

  test "a hidden command resolves by name but is not offered":
    let root = buildDemoRoot()
    check not hasValue(completeForContext(root, @[""]), "secret")
    let r = completeForContext(root, @["secret", ""])
    check valueList(r) == @["classified"]
    check cdNoFileComp in r.directives

  test "a deprecated command resolves by name but is not offered":
    let root = buildDemoRoot()
    check not hasValue(completeForContext(root, @[""]), "old")
    let r = completeForContext(root, @["old", ""])
    check valueList(r) == @["legacy"]

  test "a hidden flag is not offered but the command still works":
    let root = buildDemoRoot()
    let flags = completeForContext(root, @["secret", "--"])
    check not hasValue(flags, "--token")
    check valueList(flags) == @["--help", "-h"]

  test "a deprecated flag is not offered":
    let root = buildDemoRoot()
    let flags = completeForContext(root, @["old", "--"])
    check not hasValue(flags, "--value")
    check valueList(flags) == @["--help", "-h"]

  test "an alias resolves the command path":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["d", "--env", ""])
    check valueList(r) == @["dev", "stage", "prod"]

suite "dynamic completion: values":
  test "a current flag name is not a value":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "--env"])
    check hasValue(r, "--env")
    check hasValue(r, "-e")
    check not hasValue(r, "dev")

  test "a previous flag takes the current word as a value":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "--env", ""])
    check valueList(r) == @["dev", "stage", "prod"]
    check descriptionOf(r, "dev") == "development"
    check cdNoFileComp in r.directives

  test "a previous short flag takes the current word as a value":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "-e", "de"])
    check valueList(r) == @["dev", "stage", "prod"]

  test "a long equal form adds the prefix to every value":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "--env=de"])
    check valueList(r) == @["--env=dev", "--env=stage", "--env=prod"]
    check cdNoFileComp in r.directives

  test "a short equal form keeps its own prefix":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "-e=de"])
    check valueList(r) == @["-e=dev", "-e=stage", "-e=prod"]

  test "a bool equal form proposes full tokens":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "--force="])
    check valueList(r) == @["--force=true", "--force=false"]
    check cdNoFileComp in r.directives

  test "a dynamic positional callback supplies branch values":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["checkout", ""])
    check valueList(r) == @[
      "main", "feature/login", "release branch", ":colon-branch", "Dev"
    ]
    check descriptionOf(r, "feature/login") == "feature branch"
    check {cdNoFileComp, cdNoSpace} <= r.directives
    check render(r).endsWith(":nofile,nospace\n")

  test "the callback sees the alias path and positionals":
    let root = buildDemoRoot()
    var seen: CompletionContext
    let checkout = root.subcommands[2]
    checkout.setValidArgsFunction(
      proc(ctx: CompletionContext): CompletionResult =
        seen = ctx
        completionResult(["main"], {cdNoFileComp})
    )
    discard completeForContext(root, @["checkout", "old", "cur"])
    check seen.path == @["checkout"]
    check seen.args == @["old"]
    check seen.current == "cur"
    check seen.rootName == "demo"

  test "FilePath, DirPath and extension filters come from the flags":
    let root = buildDemoRoot()
    let file = completeForContext(root, @["serve", "--config", ""])
    check file.items.len == 0
    check file.directives == {cdFilterFiles}
    check render(file) == ":files\n"

    let dir = completeForContext(root, @["serve", "--dir", ""])
    check dir.items.len == 0
    check dir.directives == {cdFilterDirs}
    check render(dir) == ":dirs\n"

    let ext = completeForContext(root, @["serve", "--ext", ""])
    check ext.items.len == 0
    check ext.directives == {cdFilterFileExt}
    check ext.fileExts == @["rs", "ts"]
    check render(ext) == ":ext=rs,ts\n"

  test "a failing callback becomes :error with a diagnostic":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["boom", ""])
    check r.items.len == 0
    check r.directives == {cdError}
    check "boom callback" in r.diagnostic

suite "dynamic completion: parsing":
  test "double dash before the current word disables flags and commands":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["--", ""])
    check r.items.len == 0
    check r.directives == {}

  test "double dash as the current word is a flag-name prefix":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "--"])
    check hasValue(r, "--env")
    check not hasValue(r, "dev")

  test "double dash as the current word wins over a pending value flag":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "--env", "--"])
    check hasValue(r, "--env")
    check not hasValue(r, "dev")

  test "an unknown flag does not consume the next word":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["--bogus", "preset", ""])
    check valueList(r) == @["fast", "safe", "custom"]

  test "an unknown flag in the current word still offers known flags":
    let root = buildDemoRoot()
    check hasValue(completeForContext(root, @["--bogus"]), "--help")

  test "negative numbers are positionals":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["-4"])
    # The root still offers commands, but `-4` is not a flag name.
    check not hasValue(r, "--help")
    check hasValue(r, "preset")
    check cdNoFileComp in r.directives

  test "a value attached to a previous word is one token":
    let root = buildDemoRoot()
    # `--env=dev` must not leave `dev` as a positional.
    let r = completeForContext(root, @["deploy", "--env=dev", ""])
    check r.items.len == 0
    check r.directives == {}

suite "dynamic completion: output":
  test "writeCompletion prints values, descriptions, and the directive line":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["deploy", "--env", ""])
    check render(r) ==
      "dev\tdevelopment\nstage\tstaging\nprod\tproduction\n:nofile\n"

  test "runComplete writes :error to stdout and the diagnostic to stderr":
    let root = buildDemoRoot()
    let captured = runCaptured(root, @["boom", ""])
    check captured.code == 0
    check captured.stdoutText == ":error\n"
    check "boom callback" in captured.stderrText

  test "runComplete always returns zero for a valid protocol request":
    let root = buildDemoRoot()
    let captured = runCaptured(root, @["deploy", "--env", "s"])
    check captured.code == 0
    check captured.stderrText.len == 0

  test "the virtual completion command is exercised, not the tree":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["completion", ""])
    check valueList(r) == @["bash", "zsh", "fish", "pwsh", "nu"]
    check cdNoFileComp in r.directives
    let flags = completeForContext(root, @["completion", "--"])
    check valueList(flags) == @["--help", "-h"]
    let after = completeForContext(root, @["completion", "bash", ""])
    check after.items.len == 0
    check cdNoFileComp in after.directives

  test "a user completion command overrides the virtual one":
    let root = buildDemoRoot(withUserCompletion = true)
    let r = completeForContext(root, @["completion", ""])
    check r.items.len == 0
    check not hasValue(r, "bash")

  test "run handlers and required flags are not touched":
    let path = tempPath("marker")
    putEnv("DEMO_MARKER", path)
    defer:
      delEnv("DEMO_MARKER")
      if fileExists(path):
        removeFile(path)
    let root = buildDemoRoot()
    for words in [
      @[""], @["run", ""], @["serve", ""], @["deploy", "--env", ""],
      @["checkout", ""], @["boom", ""],
    ]:
      discard completeForContext(root, words)
    check not fileExists(path)
