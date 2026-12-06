## Динамический fish-completion: синтаксис и поведение через `complete -C`.
## Dynamic fish completion: syntax and behavior through `complete -C`.

import std/os
import std/osproc
import std/strutils
import std/unittest
import ../src/commands/completion/fish

const mockApp = """#!/bin/sh
if [ "$1" != "__complete" ]; then
  exit 0
fi
case "${MOCK_MODE:-plain}" in
plain) printf -- 'dev\tdevelopment\nstage\tstaging\nprod\tproduction\n:\n' ;;
eq) printf -- '--env=dev\tdevelopment\n--env=stage\tstaging\n--env=prod\tproduction\n:nofile\n' ;;
nofile) printf -- ':nofile\n' ;;
dirs) printf -- ':dirs\n' ;;
files) printf -- ':files\n' ;;
ext) printf -- ':ext=rs,ts\n' ;;
empty) printf -- ':\n' ;;
error) printf -- ':error\n' ;;
errorlist) printf -- 'dev\tdevelopment\nstage\tstaging\n:error,nospace\n' ;;
spaces) printf -- 'foo bar\twith space\n:colon\tlooks like directive\n:\n' ;;
args) shift; for a in "$@"; do printf 'ARG:%s\n' "$a"; done; printf ':\n' ;;
*) printf -- ':\n' ;;
esac
"""

proc fishUsable(): bool =
  if findExe("fish").len == 0:
    return false
  let (_, code) = execCmdEx("fish --no-config -c " & quoteShell("exit 0"))
  code == 0

proc outputLines(output: string): seq[string] =
  if output.strip.len == 0:
    return
  for line in output.strip.splitLines:
    if line.len > 0:
      result.add line

proc values(lines: seq[string]): seq[string] =
  for line in lines:
    result.add line.split('\t')[0]

proc writeExecutable(path, body: string) =
  writeFile(path, body)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec,
    fpGroupRead, fpGroupExec, fpOthersRead, fpOthersExec})

proc createFixture(name: string): string =
  result = getTempDir() / ("nimbra-fish-" & name & "-" & $getCurrentProcessId())
  if dirExists(result):
    discard execCmd("rm -rf " & quoteShell(result))
  createDir(result)
  createDir(result / "subdir")
  writeFile(result / "subdir" / "inside.txt", "")
  writeFile(result / "a.rs", "")
  writeFile(result / "b.txt", "")
  writeExecutable(result / "app", mockApp)
  writeFile(result / "app.fish", fishScript("app"))

proc removeFixture(dir: string) =
  discard execCmd("rm -rf " & quoteShell(dir))

proc fishReply(dir, cmdline, mode: string): seq[string] =
  let probe = "source " & quoteShell(dir / "app.fish") & "\ncomplete -C " &
    quoteShell(cmdline) & "\n"
  let path = dir & ":" & getEnv("PATH")
  let command = "cd " & quoteShell(dir) & " && env PATH=" & quoteShell(path) &
    " MOCK_MODE=" & quoteShell(mode) & " fish --no-config -c " & quoteShell(probe)
  let (output, code) = execCmdEx(command)
  check code == 0
  outputLines(output)

suite "fish script":
  test "the generated script is valid fish and contains the protocol":
    let script = fishScript("app")
    let file = getTempDir() / ("nimbra-fish-syntax-" & $getCurrentProcessId() & ".fish")
    writeFile(file, script)
    defer:
      removeFile(file)
    check "__app_complete" in script
    check "complete -c 'app' -f -k -a '(__app_complete)'" in script
    check "__complete" in script
    check "commandline -opc" in script
    check "commandline -ct" in script
    check "set -e out[-1]" in script
    check "__fish_complete_path" in script
    check "__fish_complete_directories" in script
    if not fishUsable():
      skip()
    else:
      check execCmd("fish -n " & quoteShell(file)) == 0

  test "the function name is sanitized and the command is quoted":
    check "__my_app_complete" in fishScript("my-app")
    check "__a_b_complete" in fishScript("a b")
    check "complete -c 'my-app'" in fishScript("my-app")
    let quoted = fishScript("it's")
    check "__it_s_complete" in quoted
    check "complete -c 'it\\'s'" in quoted
    if fishUsable():
      let file = getTempDir() / ("nimbra-fish-quote-" & $getCurrentProcessId() & ".fish")
      writeFile(file, quoted)
      defer:
        removeFile(file)
      check execCmd("fish -n " & quoteShell(file)) == 0

suite "fish dynamic completion":
  test "flag values and descriptions come from __complete":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("values")
      defer:
        removeFixture(dir)
      let lines = fishReply(dir, "app deploy --env ", "plain")
      check "dev" in values(lines)
      check "stage" in values(lines)
      check "prod" in values(lines)
      check "dev\tdevelopment" in lines
      check "prod\tproduction" in lines

  test "--flag= keeps the full token and fish filters it":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("equals")
      defer:
        removeFixture(dir)
      let lines = fishReply(dir, "app deploy --env=de", "eq")
      check values(lines) == @["--env=dev"]
      check "--env=dev\tdevelopment" in lines

  test "nofile suppresses the file fallback":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("nofile")
      defer:
        removeFixture(dir)
      check fishReply(dir, "app deploy --env ", "nofile").len == 0

  test "an empty result without directives falls back to files":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("empty")
      defer:
        removeFixture(dir)
      let files = values(fishReply(dir, "app deploy --config ", "empty"))
      check "a.rs" in files
      check "b.txt" in files

  test "error prints nothing":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("error")
      defer:
        removeFixture(dir)
      check fishReply(dir, "app deploy --env ", "error").len == 0

  test "error inside a directive list still prints nothing":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("errorlist")
      defer:
        removeFixture(dir)
      check fishReply(dir, "app deploy --env ", "errorlist").len == 0

  test "dirs and ext add their own fallbacks":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("fallbacks")
      defer:
        removeFixture(dir)
      let dirs = values(fishReply(dir, "app deploy --dir ", "dirs"))
      check "subdir/" in dirs
      check "b.txt" notin dirs
      let exts = values(fishReply(dir, "app deploy --ext ", "ext"))
      check "a.rs" in exts
      check "b.txt" notin exts
      check "subdir/" notin exts

  test "files directive lists paths":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("files")
      defer:
        removeFixture(dir)
      let files = values(fishReply(dir, "app deploy --config ", "files"))
      check "a.rs" in files
      check "b.txt" in files

  test "values with spaces and colons stay intact":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("spaces")
      defer:
        removeFixture(dir)
      let lines = fishReply(dir, "app deploy ", "spaces")
      check "foo bar\twith space" in lines
      check ":colon\tlooks like directive" in lines
      check values(lines) == @["foo bar", ":colon"]

  test "escaped current token is unescaped for __complete":
    if not fishUsable():
      skip()
    else:
      let dir = createFixture("unescape")
      defer:
        removeFixture(dir)
      let lines = fishReply(dir, "app foo\\ b", "args")
      var args: seq[string] = @[]
      for line in lines:
        if line.startsWith("ARG:"):
          args.add line[4 .. ^1]
      check args.len > 0
      check args[^1] == "foo b"
