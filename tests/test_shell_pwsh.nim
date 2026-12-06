## Динамический pwsh-completion: синтаксис и поведение через `TabExpansion2`.
## Dynamic pwsh completion: syntax and behavior through `TabExpansion2`.

import std/os
import std/osproc
import std/strutils
import std/unittest

import ../src/commands/completion/pwsh
import ../src/exceptions

type
  Match = object
    text: string
    tip: string
    kind: string

const mockApp = """
param([string]$Mode, [string]$WorkDir)
Set-Location $WorkDir
function global:app {
    if ($args.Count -eq 0 -or $args[0] -ne '__complete') { return }
    switch ($Mode) {
        'values' { "Dev`tdevelopment"; "Stage`tstaging"; ':nofile' }
        'eq' { "--env=dev`tdevelopment"; "--env=stage`tstaging"; ':nofile' }
        'empty' { ':' }
        'nofile' { ':nofile' }
        'error' { ':error' }
        'files' { ':files' }
        'dirs' { ':dirs' }
        'ext' { ':ext=rs,ts' }
        'colon' { ":colon`tlooks like directive"; "foo bar`tspace value"; ':' }
        'meta' { "tag[1]value`twildcard chars"; "price`$5`tdollar sign"; "a;b`tsemicolon"; ':nofile' }
    }
}
"""

var
  pwshChecked = false
  pwshWorks = false
  probeSeq = 0

proc psQuote(s: string): string =
  "'" & s.replace("'", "''") & "'"

proc pwshUsable(): bool =
  if not pwshChecked:
    pwshChecked = true
    if findExe("pwsh").len > 0:
      let (_, code) = execCmdEx("pwsh -NoProfile -Command " & quoteShell("exit 0"))
      pwshWorks = code == 0
  pwshWorks

proc outputLines(output: string): seq[string] =
  for line in output.strip(chars = {'\r', '\n'}).splitLines:
    if line.len > 0:
      result.add line

proc afterPrefix(line, prefix: string): string =
  if line.len > prefix.len:
    line[prefix.len .. ^1]
  else:
    ""

proc parseMatches(lines: seq[string]): seq[Match] =
  var current = Match()
  for line in lines:
    if line.startsWith("TEXT|"):
      current.text = afterPrefix(line, "TEXT|")
    elif line.startsWith("TIP|"):
      current.tip = afterPrefix(line, "TIP|")
    elif line.startsWith("TYPE|"):
      current.kind = afterPrefix(line, "TYPE|")
      result.add current
      current = Match()

proc runCompletion(mode, line: string, workDir = ""): seq[Match] =
  ## Запускает мок `app` и сгенерированный скрипт, затем `TabExpansion2`.
  ## Runs the mock `app` and the generated script, then `TabExpansion2`.
  let dir = if workDir.len > 0: workDir else: getTempDir()
  inc probeSeq
  let probe = getTempDir() / ("nimbra_pwsh_probe_" & $getCurrentProcessId() &
    "_" & $probeSeq & ".ps1")
  var body = mockApp & pwshScript("app") & "\n"
  body.add "$Line = " & psQuote(line) & "\n"
  body.add "$r = TabExpansion2 -inputScript $Line -cursorColumn $Line.Length\n"
  body.add "foreach ($m in $r.CompletionMatches) {\n"
  body.add "    Write-Output ('TEXT|' + $m.CompletionText)\n"
  body.add "    Write-Output ('TIP|' + $m.ToolTip)\n"
  body.add "    Write-Output ('TYPE|' + $m.ResultType)\n"
  body.add "}\n"
  writeFile(probe, body)
  defer:
    if fileExists(probe):
      removeFile(probe)

  let (output, code) = execCmdEx("pwsh -NoProfile -ExecutionPolicy Bypass -File " &
    quoteShell(probe) & " " & quoteShell(mode) & " " & quoteShell(dir))
  if code != 0:
    echo output
  check code == 0
  parseMatches(outputLines(output))

proc hasSuffix(matches: seq[Match], suffix: string): bool =
  for m in matches:
    if m.text.endsWith(suffix):
      return true

proc textOf(matches: seq[Match]): seq[string] =
  for m in matches:
    result.add m.text

suite "pwsh completion script generator":
  test "the script registers the completer and contains the protocol":
    let script = pwshScript("app")
    check "Register-ArgumentCompleter -Native -CommandName 'app'" in script
    check "-ScriptBlock {" in script
    check "__complete" in script
    check "CompletionResult" in script
    check "'ParameterValue'" in script
    check "CommandElements" in script
    check "StringConstantExpressionAst" in script
    check "Extent.Text" in script
    check "CompleteFilename" in script
    check "PSIsContainer" in script
    check "StartsWith($wordToComplete, [System.StringComparison]::OrdinalIgnoreCase)" in script
    check "$value.Replace(\"'\", \"''\")" in script
    check "_app_completion" in script

  test "the function name is sanitized and the command is quoted":
    let dash = pwshScript("my-app")
    check "_my_app_completion" in dash
    check "CommandName 'my-app'" in dash

    let space = pwshScript("my cool.app")
    check "_my_cool_app_completion" in space
    check "CommandName 'my cool.app'" in space

    let quoted = pwshScript("it's")
    check "_it_s_completion" in quoted
    check "CommandName 'it''s'" in quoted

    expect CliSettingError:
      discard pwshScript("")

  test "pwsh accepts the generated syntax":
    if not pwshUsable():
      echo "SKIP: pwsh is not available"
      skip()
    else:
      for root in ["app", "my-app", "it's"]:
        let file = getTempDir() / ("nimbra_pwsh_syntax_" &
          $getCurrentProcessId() & "_" & $probeSeq & ".ps1")
        inc probeSeq
        writeFile(file, pwshScript(root))
        defer:
          if fileExists(file):
            removeFile(file)
        let probe = "$e=$null; " &
          "[void][System.Management.Automation.Language.Parser]::ParseFile(" &
          psQuote(file) & ", [ref]$null, [ref]$e); " &
          "if ($null -ne $e -and $e.Count -gt 0) { " &
          "$e | ForEach-Object { Write-Error $_ }; exit 1 }"
        let (output, code) = execCmdEx("pwsh -NoProfile -Command " &
          quoteShell(probe))
        if code != 0:
          echo output
        check code == 0

suite "pwsh dynamic completion":
  test "values, descriptions, and case-insensitive prefix filtering":
    if not pwshUsable():
      echo "SKIP: pwsh is not available"
      skip()
    else:
      let one = runCompletion("values", "app de")
      check one.len == 1
      check one[0].text == "Dev"
      check one[0].tip == "development"
      check one[0].kind == "ParameterValue"

      let all = runCompletion("values", "app deploy ")
      check all.len == 2
      check textOf(all) == @["Dev", "Stage"]
      check all[0].tip == "development"
      check all[1].tip == "staging"

  test "--flag= is a complete token":
    if not pwshUsable():
      echo "SKIP: pwsh is not available"
      skip()
    else:
      let matches = runCompletion("eq", "app --env=de")
      check matches.len == 1
      check matches[0].text == "--env=dev"
      check matches[0].tip == "development"

  test "a value that starts with ':' is not treated as a directive":
    if not pwshUsable():
      echo "SKIP: pwsh is not available"
      skip()
    else:
      let matches = runCompletion("colon", "app deploy ")
      check textOf(matches) == @[":colon", "'foo bar'"]
      check matches[0].tip == "looks like directive"
      check matches[1].tip == "space value"

  test "literal prefix matching and quoting for unsafe values":
    if not pwshUsable():
      echo "SKIP: pwsh is not available"
      skip()
    else:
      let bracket = runCompletion("meta", "app tag[1]")
      check bracket.len == 1
      check bracket[0].text == "'tag[1]value'"
      check bracket[0].tip == "wildcard chars"

      let dollar = runCompletion("meta", "app price")
      check dollar.len == 1
      check dollar[0].text == "'price$5'"
      check dollar[0].tip == "dollar sign"

      # `;` не должен попадать в -inputScript: PowerShell примет его за
      # разделитель команд. Достаточно префикса `a`: кандидат `a;b` всё равно
      # проходит фильтр и должен быть вставлен в кавычках.
      # `;` must not appear in -inputScript: PowerShell treats it as a statement
      # separator. The prefix `a` is enough: `a;b` still matches and must be quoted.
      let semi = runCompletion("meta", "app a")
      check semi.len == 1
      check semi[0].text == "'a;b'"
      check semi[0].tip == "semicolon"

  test "file fallback, dirs, files, ext, nofile, and error":
    if not pwshUsable():
      echo "SKIP: pwsh is not available"
      skip()
    else:
      let dir = getTempDir() / ("nimbra_pwsh_fs_" & $getCurrentProcessId())
      if dirExists(dir):
        removeDir(dir)
      createDir(dir)
      createDir(dir / "subdir")
      writeFile(dir / "a.rs", "")
      writeFile(dir / "b.txt", "")
      writeFile(dir / "c.ts", "")
      defer:
        removeDir(dir)

      let plain = runCompletion("empty", "app deploy ", dir)
      check hasSuffix(plain, "a.rs")
      check hasSuffix(plain, "b.txt")
      check hasSuffix(plain, "subdir")

      let files = runCompletion("files", "app deploy ", dir)
      check hasSuffix(files, "a.rs")
      check hasSuffix(files, "subdir")

      let dirs = runCompletion("dirs", "app deploy ", dir)
      check dirs.len == 1
      check hasSuffix(dirs, "subdir")
      check dirs[0].kind == "ProviderContainer"

      let ext = runCompletion("ext", "app deploy ", dir)
      check hasSuffix(ext, "a.rs")
      check hasSuffix(ext, "c.ts")
      check not hasSuffix(ext, "b.txt")
      check not hasSuffix(ext, "subdir")

      let nofile = runCompletion("nofile", "app deploy ", dir)
      check nofile.len == 0

      let err = runCompletion("error", "app deploy ", dir)
      check err.len == 0

      let afterEq = runCompletion("empty", "app --env=de", dir)
      check afterEq.len == 0
