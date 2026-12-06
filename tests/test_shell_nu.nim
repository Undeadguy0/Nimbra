## Тесты генератора Nushell-completion (`__complete` + `export extern`).
## Nushell completion script generator tests (`__complete` + `export extern`).

import std/json
import std/os
import std/osproc
import std/strutils
import std/tempfiles
import std/unittest

import ../src/commands/completion/nu

const mockApp = """#!/bin/sh
if [ -n "$MOCK_LOG" ]; then
  printf '%s\n' "$@" > "$MOCK_LOG"
fi
case "$MOCK_MODE" in
  values) printf 'dev\tdevelopment\nstage\tstaging\n:nofile\n' ;;
  plain) printf 'dev\tdevelopment\nstage\tstaging\n:\n' ;;
  empty) printf ':\n' ;;
  dirs) printf ':dirs\n' ;;
  files) printf ':files\n' ;;
  ext) printf ':ext=rs\n' ;;
  targz) printf ':ext=tar.gz\n' ;;
  error) printf ':error\n' ;;
  mixed) printf 'key:value\tdesc:colon\nfoo bar\twith space\n:nofile\n' ;;
  nofile) printf ':nofile\n' ;;
esac
"""

let runtimeExterns = @[
  NuExtern(path: @[], flags: @[
    NuFlag(long: "env", short: 'e', aliases: @[], takesValue: true),
    NuFlag(long: "verbose", short: 'v', aliases: @[], takesValue: false),
  ]),
  NuExtern(path: @["deploy"], flags: @[
    NuFlag(long: "env", short: 'e', aliases: @[], takesValue: true),
  ]),
]

proc nuUsable(): bool =
  if findExe("nu").len == 0:
    return false
  let (_, code) = execCmdEx("nu --version")
  code == 0

proc nuRuntimeUsable(): bool =
  ## Runtime-тесты опираются на POSIX-шаблон (`cd`, `PATH=...`, sh-mock),
  ## поэтому на Windows с nu они дают ложный провал ещё до запуска nu.
  ## Runtime tests rely on a POSIX harness (`cd`, `PATH=...`, sh mock),
  ## so on Windows with nu installed they would fail before nu runs.
  not defined(windows) and nuUsable()

proc writeExecutable(path, content: string) =
  writeFile(path, content)
  setFilePermissions(path, {
    fpUserRead, fpUserWrite, fpUserExec,
    fpGroupRead, fpGroupExec,
    fpOthersRead, fpOthersExec,
  })

proc completionValues(items: JsonNode): seq[string] =
  for item in items:
    if item.hasKey("value"):
      result.add item["value"].getStr

proc completionDescriptions(items: JsonNode): seq[string] =
  for item in items:
    if item.hasKey("description"):
      result.add item["description"].getStr

proc runNu(tmp, scriptPath, mode, line: string): JsonNode =
  ## Полные записи `{value, description}` из `commandline complete --detailed`.
  ## Full `{value, description}` records from `commandline complete --detailed`.
  let probe = "source " & quoteShell(scriptPath) & "; " &
    quoteShell(line) & " | commandline complete --detailed | to json"
  let command = "cd " & quoteShell(tmp) &
    " && PATH=" & quoteShell(tmp / "bin" & ":" & getEnv("PATH")) &
    " MOCK_MODE=" & quoteShell(mode) &
    " MOCK_LOG=" & quoteShell(tmp / "args.log") &
    " nu -c " & quoteShell(probe)
  let (output, code) = execCmdEx(command)
  check code == 0
  result = parseJson(output.strip)

proc runNuPlace(tmp, scriptPath, line: string): seq[string] =
  let probe = "source " & quoteShell(scriptPath) & "; " &
    quoteShell(line) & " | commandline complete --input | get place.command | to json"
  let command = "cd " & quoteShell(tmp) &
    " && PATH=" & quoteShell(tmp / "bin" & ":" & getEnv("PATH")) &
    " MOCK_MODE=" & quoteShell("values") &
    " nu -c " & quoteShell(probe)
  let (output, code) = execCmdEx(command)
  check code == 0
  let node = parseJson(output.strip)
  for item in node:
    result.add item.getStr

suite "nushell completion script generator":
  setup:
    let tmp = createTempDir("nimbra_", "_nu").expandFilename
    createDir(tmp / "bin")
    writeExecutable(tmp / "bin" / "app", mockApp)
    writeFile(tmp / "alpha.txt", "")
    writeFile(tmp / "beta.rs", "")
    writeFile(tmp / "archive.tar.gz", "")
    createDir(tmp / "subdir")
    let scriptPath = tmp / "completion.nu"
    writeFile(scriptPath, nuScript("app", runtimeExterns))

  teardown:
    removeDir(tmp)

  test "script contains the completer, externs and protocol call":
    let script = nuScript("app", @[
      NuExtern(path: @[], flags: @[
        NuFlag(long: "env", short: 'e', aliases: @["environment"], takesValue: true),
        NuFlag(long: "verbose", short: 'v', aliases: @[], takesValue: false),
        NuFlag(long: "config", short: '\0', aliases: @[], takesValue: true),
      ]),
      NuExtern(path: @["deploy"], flags: @[
        NuFlag(long: "port", short: 'p', aliases: @[], takesValue: true),
      ]),
    ])
    check "def nu-complete-app [place: record]" in script
    check "__complete ...$words" in script
    check "str starts-with \":\"" in script
    check "split row \"\\t\"" in script
    check "export extern \"app\" [" in script
    check "export extern \"app deploy\" [" in script
    check "...args: string@\"nu-complete-app\"" in script
    check "--env(-e): string@\"nu-complete-app\"" in script
    check "--environment: string@\"nu-complete-app\"" in script
    check "--verbose(-v)" in script
    check "--config: string@\"nu-complete-app\"" in script
    check "--port(-p): string@\"nu-complete-app\"" in script

  test "the generated script uses $place.command words without split row":
    let script = nuScript("app", runtimeExterns)
    check "($place.command | first)" in script
    check "split row \" \"" notin script

  test "the completer name is sanitized":
    check "def nu-complete-my_app [place: record]" in nuScript("my-app", @[])
    check "def nu-complete-a_b [place: record]" in nuScript("a b", @[])
    check "nu-complete-a_b_c" in nuScript("a-b.c", @[])

  test "root and paths are escaped for Nu strings":
    let script = nuScript("my\"app", @[
      NuExtern(path: @[], flags: @[]),
      NuExtern(path: @["say \"hi\""], flags: @[]),
    ])
    check "export extern \"my\\\"app\" [" in script
    check "export extern \"my\\\"app say \\\"hi\\\"\" [" in script

  test "nu accepts the generated script":
    if not nuUsable():
      echo "SKIP: nu is not available"
      skip()
    else:
      let (_, code) = execCmdEx("nu -c " & quoteShell("source " & scriptPath))
      check code == 0

  test "values and descriptions reach the menu":
    if not nuRuntimeUsable():
      skip()
    else:
      let items = runNu(tmp, scriptPath, "values", "app deploy --env de")
      check completionValues(items) == @["dev"]
      check completionDescriptions(items) == @["development"]

  test "place.command includes the current word and __complete gets the path":
    if not nuRuntimeUsable():
      skip()
    else:
      let place = runNuPlace(tmp, scriptPath, "app deploy --env de")
      check place.len > 0
      check place[^1] == "de"
      check "deploy" in place.join(" ")

      discard runNu(tmp, scriptPath, "values", "app deploy --env de")
      let args = readFile(tmp / "args.log").strip.splitLines
      check args == @["__complete", "deploy", "--env", "de"]

  test "the directive line is not offered as a value":
    if not nuRuntimeUsable():
      skip()
    else:
      let items = runNu(tmp, scriptPath, "values", "app ")
      check "dev" in completionValues(items)
      check "stage" in completionValues(items)
      check ":nofile" notin completionValues(items)

  test "an empty list falls back to files unless nofile is set":
    if not nuRuntimeUsable():
      skip()
    else:
      let fallback = runNu(tmp, scriptPath, "empty", "app al")
      check "alpha.txt" in completionValues(fallback)

      let nofile = runNu(tmp, scriptPath, "nofile", "app al")
      check "alpha.txt" notin completionValues(nofile)

  test "dirs, files and ext choose a file fallback":
    if not nuRuntimeUsable():
      skip()
    else:
      let dirs = runNu(tmp, scriptPath, "dirs", "app su")
      check "subdir/" in completionValues(dirs)

      let files = runNu(tmp, scriptPath, "files", "app al")
      check "alpha.txt" in completionValues(files)

      let ext = runNu(tmp, scriptPath, "ext", "app be")
      check "beta.rs" in completionValues(ext)
      check "alpha.txt" notin completionValues(ext)

  test "ext=tar.gz matches the full filename suffix":
    if not nuRuntimeUsable():
      skip()
    else:
      let items = runNu(tmp, scriptPath, "targz", "app ar")
      let values = completionValues(items)
      check "archive.tar.gz" in values
      check "alpha.txt" notin values

  test "root path fallback keeps / as the parent":
    if not nuRuntimeUsable():
      skip()
    else:
      let items = runNu(tmp, scriptPath, "empty", "app /")
      let values = completionValues(items)
      check values.len > 0
      for value in values:
        check value.startsWith("/")

  test "error returns no values and no files":
    if not nuRuntimeUsable():
      skip()
    else:
      let items = runNu(tmp, scriptPath, "error", "app al")
      check completionValues(items).len == 0

  test "values with colons and spaces survive parsing":
    if not nuRuntimeUsable():
      skip()
    else:
      let items = runNu(tmp, scriptPath, "mixed", "app ")
      let values = completionValues(items)
      check "key:value" in values
      check "foo bar" in values
      let descs = completionDescriptions(items)
      check "desc:colon" in descs
      check "with space" in descs
