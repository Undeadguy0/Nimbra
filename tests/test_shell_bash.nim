## Тесты генератора bash-скрипта динамического completion (`__complete`).
## Dynamic bash completion script generator tests (`__complete`).

import std/os
import std/osproc
import std/strutils
import std/unittest
import ../src/commands/completion/bash
import ../src/exceptions

proc bashUsable(): bool =
  if findExe("bash").len == 0:
    return false
  let (_, code) = execCmdEx("bash --noprofile --norc -c " & quoteShell("exit 0"))
  code == 0

proc bashVersion(): tuple[major, minor: int] =
  ## macOS ships bash 3.2; `compopt -o nosort` needs bash 4.4+.
  let (output, code) = execCmdEx(
    "bash --noprofile --norc -c " &
      quoteShell("printf '%s %s' \"${BASH_VERSINFO[0]}\" \"${BASH_VERSINFO[1]}\"")
  )
  if code == 0:
    let parts = output.strip.splitWhitespace
    if parts.len == 2:
      try:
        return (parseInt(parts[0]), parseInt(parts[1]))
      except ValueError:
        discard
  (0, 0)

proc bashSupportsNosort(): bool =
  let (major, minor) = bashVersion()
  major > 4 or (major == 4 and minor >= 4)

proc outputLines(output: string): seq[string] =
  if output.strip(chars = {'\r', '\n'}).len == 0:
    return @[]
  for line in output.splitLines:
    if line.len > 0:
      result.add line

proc runBashCompletion(
    script: string,
    binDir: string,
    compLine: string,
    compPoint: int = -1,
    fnName: string = "_app_completion",
    workDir: string = "",
    compWorbreaks: string = "",
): tuple[reply: seq[string], opts: seq[string]] =
  let pt = if compPoint < 0: compLine.len else: compPoint
  var probe = ""
  if workDir.len > 0:
    probe.add "cd " & quoteShell(workDir) & " || exit 1\n"
  probe.add "export PATH=" & quoteShell(binDir) & ":\"$PATH\"\n"
  if compWorbreaks.len > 0:
    probe.add "COMP_WORDBREAKS=" & quoteShell(compWorbreaks) & "\n"
  probe.add "_MOCK_COMPOPTS=()\n"
  probe.add "compopt() { _MOCK_COMPOPTS+=(\"$*\"); }\n"
  probe.add script & "\n"
  probe.add "COMP_LINE=" & quoteShell(compLine) & "\n"
  probe.add "COMP_POINT=" & $pt & "\n"
  probe.add fnName & "\n"
  probe.add "for r in \"${COMPREPLY[@]}\"; do printf 'R:%s\\n' \"$r\"; done\n"
  probe.add "for o in \"${_MOCK_COMPOPTS[@]}\"; do printf 'O:%s\\n' \"$o\"; done\n"
  let (output, code) = execCmdEx("bash --noprofile --norc -c " & quoteShell(probe))
  check code == 0
  for line in outputLines(output):
    if line.startsWith("R:"):
      result.reply.add line[2 .. ^1]
    elif line.startsWith("O:"):
      result.opts.add line[2 .. ^1]

proc writeExecutable(path, content: string) =
  writeFile(path, content)
  when defined(posix):
    var perms = getFilePermissions(path)
    perms.incl fpUserExec
    perms.incl fpGroupExec
    perms.incl fpOthersExec
    setFilePermissions(path, perms)

suite "bash completion script generator":
  test "syntax check via bash -n and required tokens":
    let script = bashScript("app")
    check "__complete" in script
    check "COMP_LINE" in script
    check "COMP_POINT" in script
    check "mapfile" in script
    check "compopt" in script
    check "printf '%q'" in script
    check "_app_completion()" in script
    check "complete -F _app_completion -- 'app'" in script

    if not bashUsable():
      echo "SKIP: bash is not available"
      skip()
    else:
      let tmpFile = getTempDir() / "nimbra_test_bash_syntax.bash"
      defer:
        if fileExists(tmpFile):
          removeFile(tmpFile)
      writeFile(tmpFile, script)
      check execCmd("bash -n " & quoteShell(tmpFile)) == 0

  test "function name sanitization and empty name error":
    let scriptDash = bashScript("my-app")
    check "_my_app_completion()" in scriptDash
    check "complete -F _my_app_completion -- 'my-app'" in scriptDash

    let scriptSpace = bashScript("my cool.app")
    check "_my_cool_app_completion()" in scriptSpace
    check "complete -F _my_cool_app_completion -- 'my cool.app'" in scriptSpace

    expect CliSettingError:
      discard bashScript("")

  test "mock __complete: basic completion, --flag= filtering, and descriptions stripped":
    if not bashUsable():
      echo "SKIP: bash is not available"
      skip()
    else:
      let tmpDir = getTempDir() / "nimbra_test_bash_mock_" & $getCurrentProcessId()
      createDir(tmpDir)
      defer:
        removeDir(tmpDir)

      let appPath = tmpDir / "app"
      writeExecutable(appPath, """#!/usr/bin/env bash
if [[ "$1" == "__complete" ]]; then
  shift
  last="${!#}"
  if [[ "$last" == --env=* ]]; then
    printf -- '--env=dev\tdevelopment\n'
    printf -- '--env=stage\tstaging\n'
    printf ':nofile\n'
  else
    printf 'dev\tdevelopment\n'
    printf 'stage\tstaging\n'
    printf ':nofile\n'
  fi
fi
""")
      let script = bashScript("app")

      # 1. COMP_LINE="app deploy --env " -> COMPREPLY=("dev" "stage")
      let (reply1, opts1) = runBashCompletion(script, tmpDir, "app deploy --env ")
      check reply1 == @["dev", "stage"]
      check "-o default" notin opts1

      # 2. --env=de -> filter leaves only dev (default COMP_WORDBREAKS includes '='),
      # no file fallback. Полный кандидат сохраняется без '=' в COMP_WORDBREAKS
      # (см. отдельный регрессионный тест).
      # Default COMP_WORDBREAKS includes '=' so only the suffix is inserted;
      # without '=' the full candidate is kept (see dedicated regression test).
      let (reply2, opts2) = runBashCompletion(script, tmpDir, "app deploy --env=de")
      check reply2 == @["dev"]
      check "-o default" notin opts2

      # 3. --env=unknown -> empty COMPREPLY, still no default file fallback because cur has '='
      let (replyEqEmpty, optsEqEmpty) = runBashCompletion(script, tmpDir, "app deploy --env=zzz")
      check replyEqEmpty.len == 0
      check "-o default" notin optsEqEmpty

  test "mock __complete: --flag= respects COMP_WORDBREAKS '=' handling":
    if not bashUsable():
      echo "SKIP: bash is not available"
      skip()
    else:
      let tmpDir = getTempDir() / "nimbra_test_bash_eq_" & $getCurrentProcessId()
      createDir(tmpDir)
      defer:
        removeDir(tmpDir)

      let appPath = tmpDir / "app"
      writeExecutable(appPath, """#!/usr/bin/env bash
if [[ "$1" == "__complete" ]]; then
  shift
  last="${!#}"
  if [[ "$last" == --env=* ]]; then
    printf -- '--env=dev\tdevelopment\n'
    printf -- '--env=stage\tstaging\n'
    printf ':nofile\n'
  else
    printf 'dev\tdevelopment\n'
    printf 'stage\tstaging\n'
    printf ':nofile\n'
  fi
fi
""")
      let script = bashScript("app")

      # COMP_WORDBREAKS содержит '=': readline заменяет только хвост после '='.
      # COMP_WORDBREAKS contains '=': readline replaces only the suffix after '='.
      let (replyEq, _) = runBashCompletion(
        script, tmpDir, "app deploy --env=de",
        compWorbreaks = " \t\n\"'><=;|&(:")
      check replyEq == @["dev"]

      # Без '=' в COMP_WORDBREAKS вставляется полный кандидат.
      # Without '=' in COMP_WORDBREAKS the full candidate is inserted.
      let (replyNoEq, _) = runBashCompletion(
        script, tmpDir, "app deploy --env=de",
        compWorbreaks = " \t\n\"'><;|&(:")
      check replyNoEq == @["--env=dev"]

  test "mock __complete: :error directive":
    if not bashUsable():
      echo "SKIP: bash is not available"
      skip()
    else:
      let tmpDir = getTempDir() / "nimbra_test_bash_err_" & $getCurrentProcessId()
      createDir(tmpDir)
      defer:
        removeDir(tmpDir)

      let appPath = tmpDir / "app"
      writeExecutable(appPath, """#!/usr/bin/env bash
printf 'should_not_appear\tbad\n'
printf ':error\n'
""")
      let script = bashScript("app")
      let (reply, opts) = runBashCompletion(script, tmpDir, "app ")
      check reply.len == 0
      check "+o default" in opts

  test "mock __complete: values with spaces escaped and values starting with ':'":
    if not bashUsable():
      echo "SKIP: bash is not available"
      skip()
    else:
      let tmpDir = getTempDir() / "nimbra_test_bash_special_" & $getCurrentProcessId()
      createDir(tmpDir)
      defer:
        removeDir(tmpDir)

      let appPath = tmpDir / "app"
      writeExecutable(appPath, """#!/usr/bin/env bash
printf 'foo bar\twith space\n'
printf ':colon_val\tstarts with colon\n'
printf ':nofile,nospace,keeporder\n'
""")
      let script = bashScript("app")
      let (reply, opts) = runBashCompletion(script, tmpDir, "app ")
      check reply == @["foo\\ bar", ":colon_val"]
      check "-o nospace" in opts
      if bashSupportsNosort():
        check "-o nosort" in opts
      else:
        check "-o nosort" notin opts

  test "mock __complete: dirs, files, ext, and default fallback directives":
    if not bashUsable():
      echo "SKIP: bash is not available"
      skip()
    else:
      let tmpDir = getTempDir() / "nimbra_test_bash_fs_" & $getCurrentProcessId()
      let binDir = tmpDir / "bin"
      let workDir = tmpDir / "work"
      createDir(binDir)
      createDir(workDir)
      createDir(workDir / "sub_dir")
      writeFile(workDir / "alpha.rs", "")
      writeFile(workDir / "beta.ts", "")
      writeFile(workDir / "gamma.txt", "")
      defer:
        removeDir(tmpDir)

      let appPath = binDir / "app"
      let script = bashScript("app")

      # Case 1: :dirs
      writeExecutable(appPath, """#!/usr/bin/env bash
printf ':dirs\n'
""")
      let (replyDirs, _) = runBashCompletion(script, binDir, "app sub", workDir = workDir)
      check replyDirs == @["sub_dir"]

      # Case 2: :files
      writeExecutable(appPath, """#!/usr/bin/env bash
printf ':files\n'
""")
      let (replyFiles, _) = runBashCompletion(script, binDir, "app alpha", workDir = workDir)
      check replyFiles == @["alpha.rs"]

      # Case 3: :ext=rs,ts
      writeExecutable(appPath, """#!/usr/bin/env bash
printf ':ext=rs,ts\n'
""")
      let (replyExt, _) = runBashCompletion(script, binDir, "app ", workDir = workDir)
      check "alpha.rs" in replyExt
      check "beta.ts" in replyExt
      check "gamma.txt" notin replyExt

      # Case 4: empty list and no directive -> compopt -o default
      writeExecutable(appPath, """#!/usr/bin/env bash
printf ':\n'
""")
      let (replyDef, optsDef) = runBashCompletion(script, binDir, "app ", workDir = workDir)
      check replyDef.len == 0
      check "-o default" in optsDef

  test "mock __complete: default file fallback without compopt":
    if not bashUsable():
      echo "SKIP: bash is not available"
      skip()
    else:
      let tmpDir = getTempDir() / "nimbra_test_bash_nocompopt_" & $getCurrentProcessId()
      let binDir = tmpDir / "bin"
      let workDir = tmpDir / "work"
      createDir(binDir)
      createDir(workDir)
      writeFile(workDir / "alpha.txt", "")
      defer:
        removeDir(tmpDir)

      let appPath = binDir / "app"
      writeExecutable(appPath, """#!/usr/bin/env bash
printf ':\n'
""")
      let script = bashScript("app")
      let probe =
        "cd " & quoteShell(workDir) & " || exit 1\n" &
        "export PATH=" & quoteShell(binDir) & ":\"$PATH\"\n" &
        "enable -n compopt\n" &
        script & "\n" &
        "COMP_LINE='app al'\n" &
        "COMP_POINT=${#COMP_LINE}\n" &
        "_app_completion\n" &
        "for r in \"${COMPREPLY[@]}\"; do printf '%s\\n' \"$r\"; done\n"
      let (output, code) = execCmdEx("bash --noprofile --norc -c " & quoteShell(probe))
      check code == 0
      check "alpha.txt" in outputLines(output)

  test "quote-aware splitter and command separators":
    if not bashUsable():
      echo "SKIP: bash is not available"
      skip()
    else:
      let tmpDir = getTempDir() / "nimbra_test_bash_quotes_" & $getCurrentProcessId()
      createDir(tmpDir)
      defer:
        removeDir(tmpDir)

      let appPath = tmpDir / "app"
      writeExecutable(appPath, """#!/usr/bin/env bash
if [[ "$1" == "__complete" ]]; then
  shift
  for arg in "$@"; do
    printf '%s\n' "$arg"
  done
  printf ':nofile\n'
fi
""")
      let script = bashScript("app")
      # After pipe `|`, quoted argument with spaces, escaped space, then empty current word:
      let (reply, _) = runBashCompletion(
        script,
        tmpDir,
        "echo hi | app \"hello world\" 'single quoted' a\\ b ",
      )
      check reply == @["hello\\ world", "single\\ quoted", "a\\ b", "''"]

  test "fallback to COMP_WORDS when COMP_LINE is empty":
    if not bashUsable():
      echo "SKIP: bash is not available"
      skip()
    else:
      let tmpDir = getTempDir() / "nimbra_test_bash_fallback_" & $getCurrentProcessId()
      createDir(tmpDir)
      defer:
        removeDir(tmpDir)

      let appPath = tmpDir / "app"
      writeExecutable(appPath, """#!/usr/bin/env bash
printf 'dev\tdevelopment\n'
printf 'stage\tstaging\n'
printf ':nofile\n'
""")
      let script = bashScript("app")
      let probe =
        "export PATH=" & quoteShell(tmpDir) & ":\"$PATH\"\n" &
        script & "\n" &
        "COMP_LINE=\"\"\n" &
        "COMP_WORDS=(app deploy d)\n" &
        "COMP_CWORD=2\n" &
        "_app_completion\n" &
        "printf '%s\\n' \"${COMPREPLY[@]}\"\n"
      let (output, code) = execCmdEx("bash --noprofile --norc -c " & quoteShell(probe))
      check code == 0
      check outputLines(output) == @["dev"]
