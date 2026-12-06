## Динамический zsh-completion: синтаксис и ветки директив.
## Dynamic zsh completion: syntax and directive branches.

import std/os
import std/osproc
import std/sequtils
import std/strutils
import std/tempfiles
import std/unittest

import ../src/commands/completion/zsh

const mockApp = """#!/bin/sh
case "$MOCK_MODE" in
  values) printf 'dev\tdevelopment\nstage\tstaging\n:nofile\n' ;;
  plain) printf 'dev\tdevelopment\nstage\tstaging\n:\n' ;;
  eq) printf -- '--env=dev\tdev\n:\n' ;;
  dirs) printf ':dirs\n' ;;
  files) printf ':files\n' ;;
  files_values) printf 'dev\tdevdir\n:files\n' ;;
  ext1) printf ':ext=rs\n' ;;
  ext2) printf ':ext=rs,ts\n' ;;
  error) printf ':error\n' ;;
  empty) printf ':\n' ;;
  nofile) printf ':nofile\n' ;;
  mixed) printf 'foo bar\twith space\nkey:value\tdesc:colon\n:nofile\n' ;;
  keep) printf 'b\tbeta\na\talpha\n:nofile,keeporder\n' ;;
  nospace) printf 'x\txdesc\n:nofile,nospace\n' ;;
  both) printf 'b\tbeta\na\talpha\n:nofile,keeporder,nospace\n' ;;
esac
"""

proc shellUsable(name: string): bool =
  ## `findExe` may find a launcher that does not actually run.
  if findExe(name).len == 0:
    return false
  let (_, code) = execCmdEx(name & " -f -c " & quoteShell("exit 0"))
  code == 0

proc zshRuntimeUsable(): bool =
  ## POSIX-харнес runZsh использует `PATH=... MOCK_MODE=... zsh ...`.
  ## The POSIX runZsh harness uses `PATH=... MOCK_MODE=... zsh ...`.
  not defined(windows) and shellUsable("zsh")

proc outputLines(output: string): seq[string] =
  for line in output.strip.splitLines:
    if line.len > 0:
      result.add line

proc marked(output, prefix: string): seq[string] =
  ## Строки с префиксом без него; значение может быть пустым.
  ## Prefixed lines without the prefix; the value may be empty.
  for line in outputLines(output):
    if line.startsWith(prefix):
      result.add line[prefix.len .. ^1]

proc hasFileCall(output, args: string): bool =
  args in marked(output, "FILES|")

proc compaddLines(output: string): seq[string] =
  for line in outputLines(output):
    if line.startsWith("COMPADD|"):
      result.add line

proc runZsh(tmp, scriptPath, mode, words: string, current: int): string =
  ## Запускает сгенерированную функцию с заглушками `compdef`, `_files`,
  ## `compadd` и mock-программой из PATH.
  ## Runs the generated function with stubbed `compdef`, `_files`, `compadd`
  ## and a mock program on PATH.
  let probe = """
compdef() { : }
_files() { print -r -- "FILES|$*" }
compadd() {
  local descs_name="" has_nospace=0 group="" have_d=0
  local -a vals
  while (( $# )); do
    case "$1" in
      -d) descs_name="$2"; have_d=1; shift 2 ;;
      -S) has_nospace=1; shift 2 ;;
      -V) group="$2"; shift 2 ;;
      --) shift; break ;;
      -*) shift ;;
      *) break ;;
    esac
  done
  vals=("$@")
  local -a ds
  if (( have_d )); then ds=("${(@P)descs_name}"); fi
  print -r -- "COMPADD|group=${group}|nospace=${has_nospace}|descs=${have_d}"
  local i
  for (( i=1; i<=${#vals[@]}; i++ )); do
    print -r -- "V|${vals[i]}"
    print -r -- "D|${ds[i]-}"
  done
}
source """ & quoteShell(scriptPath) & "\n" &
    "words=(" & words & ")\n" &
    "CURRENT=" & $current & "\n" &
    "_app_completion\n"
  let command = "PATH=" & quoteShell(tmp / "bin" & ":" & getEnv("PATH")) &
    " MOCK_MODE=" & quoteShell(mode) &
    " zsh -f -c " & quoteShell(probe)
  let (output, code) = execCmdEx(command)
  check code == 0
  output

suite "zsh completion script":
  setup:
    let tmp = createTempDir("nimbra_", "_zsh").expandFilename
    createDir(tmp / "bin")
    let appPath = tmp / "bin" / "app"
    writeFile(appPath, mockApp)
    setFilePermissions(appPath, {
      fpUserRead, fpUserWrite, fpUserExec,
      fpGroupRead, fpGroupExec,
      fpOthersRead, fpOthersExec,
    })
    let scriptPath = tmp / "completion.zsh"
    writeFile(scriptPath, zshScript("app"))

  teardown:
    removeDir(tmp)

  test "the script registers the completion function":
    let script = zshScript("app")
    check "#compdef app" in script
    check "compdef _app_completion 'app'" in script
    check "__complete" in script
    check "compadd" in script
    check "_files" in script
    check "_app_completion()" in script

  test "the function name is sanitized":
    let script = zshScript("my-app")
    check "_my_app_completion()" in script
    check "compdef _my_app_completion 'my-app'" in script
    let spaced = zshScript("my app")
    check "_my_app_completion()" in spaced
    check "compdef _my_app_completion 'my app'" in spaced
    check "#compdef my app" notin spaced
    check "_a_b_completion()" in zshScript("a b")

  test "zsh accepts the generated syntax":
    if not shellUsable("zsh"):
      skip()
    else:
      check execCmd("zsh -n " & quoteShell(scriptPath)) == 0

  test "values and descriptions reach compadd":
    if not zshRuntimeUsable():
      skip()
    else:
      let output = runZsh(tmp, scriptPath, "values", "app deploy --env ''", 4)
      check marked(output, "V|") == @["dev", "stage"]
      check marked(output, "D|") == @["development", "staging"]
      check compaddLines(output).len == 1
      check not hasFileCall(output, "")
      check not hasFileCall(output, "-/")

  test "a non-empty list without a file directive has no file fallback":
    if not zshRuntimeUsable():
      skip()
    else:
      let output = runZsh(tmp, scriptPath, "plain", "app deploy --env ''", 4)
      check marked(output, "V|") == @["dev", "stage"]
      check not outputLines(output).anyIt(it.startsWith("FILES|"))

  test "--flag= is a full token and gets no file fallback":
    if not zshRuntimeUsable():
      skip()
    else:
      let output = runZsh(tmp, scriptPath, "eq", "app deploy --env=de", 3)
      check marked(output, "V|") == @["--env=dev"]
      check marked(output, "D|") == @["dev"]
      check not outputLines(output).anyIt(it.startsWith("FILES|"))

  test "dirs, files and ext choose the right fallback":
    if not zshRuntimeUsable():
      skip()
    else:
      let dirsOut = runZsh(tmp, scriptPath, "dirs", "app deploy ''", 3)
      check hasFileCall(dirsOut, "-/")
      check compaddLines(dirsOut).len == 0

      let filesOut = runZsh(tmp, scriptPath, "files", "app deploy ''", 3)
      check hasFileCall(filesOut, "")

      let withValues = runZsh(tmp, scriptPath, "files_values", "app deploy ''", 3)
      check marked(withValues, "V|") == @["dev"]
      check hasFileCall(withValues, "")

      let extOne = runZsh(tmp, scriptPath, "ext1", "app deploy ''", 3)
      check hasFileCall(extOne, "-g *.rs")

      let extMany = runZsh(tmp, scriptPath, "ext2", "app deploy ''", 3)
      check hasFileCall(extMany, "-g *.(rs|ts)")
      check "setopt localoptions extendedglob" in zshScript("app")

  test "an empty list falls back to files unless nofile is set":
    if not zshRuntimeUsable():
      skip()
    else:
      let emptyOut = runZsh(tmp, scriptPath, "empty", "app deploy ''", 3)
      check emptyOut.contains("FILES|")

      let nofileOut = runZsh(tmp, scriptPath, "nofile", "app deploy ''", 3)
      check not nofileOut.contains("FILES|")

  test "error adds nothing":
    if not zshRuntimeUsable():
      skip()
    else:
      let output = runZsh(tmp, scriptPath, "error", "app deploy --env ''", 4)
      check compaddLines(output).len == 0
      check not output.contains("FILES|")

  test "nospace and keeporder are applied":
    if not zshRuntimeUsable():
      skip()
    else:
      let nospaceOut = runZsh(tmp, scriptPath, "nospace", "app deploy --x ''", 4)
      check compaddLines(nospaceOut).len == 1
      check "nospace=1" in compaddLines(nospaceOut)[0]

      let keepOut = runZsh(tmp, scriptPath, "keep", "app deploy ''", 3)
      check marked(keepOut, "V|") == @["b", "a"]
      check "group=values" in compaddLines(keepOut)[0]
      check "nospace=0" in compaddLines(keepOut)[0]

      let bothOut = runZsh(tmp, scriptPath, "both", "app deploy ''", 3)
      check marked(bothOut, "V|") == @["b", "a"]
      check "group=values" in compaddLines(bothOut)[0]
      check "nospace=1" in compaddLines(bothOut)[0]

  test "spaces and colons inside values survive parsing":
    if not zshRuntimeUsable():
      skip()
    else:
      let output = runZsh(tmp, scriptPath, "mixed", "app deploy ''", 3)
      check marked(output, "V|") == @["foo bar", "key:value"]
      check marked(output, "D|") == @["with space", "desc:colon"]
