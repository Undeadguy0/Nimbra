## Протокол и интеграция оболочек на реальном бинарнике фикстуры.
## Protocol and shell integration against the real fixture binary.
##
## Модуль не подключён в `tests/all_tests.nim`: это делает координатор после
## merge. Оболочки, которых нет в системе, пропускаются через `shellUsable`.
## The module is not wired into `tests/all_tests.nim`: the coordinator does that
## after merge. Shells missing on the machine are skipped via `shellUsable`.

import std/json
import std/os
import std/osproc
import std/sequtils
import std/streams
import std/strtabs
import std/strutils
import std/tempfiles
import std/unittest

import ../src/nimbra
import ../src/commands/completion_protocol
import ./completion_demo_app

const projectRoot = currentSourcePath().parentDir.parentDir

type
  Fixture = object
    dir, binDir, workDir, demo, demo2: string

  Capture = object
    stdoutText, stderrText: string
    code: int

var fixtureCache: Fixture
var fixtureReady = false
var tempCounter = 0

proc drain(s: Stream): string =
  ## `readAll` stops on a short read, but a pipe returns a short read whenever
  ## less data is available than requested. Loop until a real EOF.
  var buffer: array[1024, char]
  while true:
    let n = s.readData(addr buffer[0], buffer.len)
    if n <= 0:
      break
    let old = result.len
    result.setLen(old + n)
    copyMem(addr result[old], addr buffer[0], n)

proc envTable(extra: openArray[(string, string)]): StringTableRef =
  ## The full environment with `extra` applied; `startProcess` replaces it.
  when defined(windows):
    result = newStringTable(modeCaseInsensitive)
  else:
    result = newStringTable(modeCaseSensitive)
  for key, value in envPairs():
    result[key] = value
  for (key, value) in extra:
    result[key] = value

proc captureArgs(
    exe: string,
    args: openArray[string],
    workDir = "",
    extraEnv: openArray[(string, string)] = [],
): Capture =
  ## Runs `exe` with an argument vector, no shell involved. This keeps the
  ## harness working on Windows, where `cd ... && ...` and redirection are not
  ## understood by the process launcher.
  var argv = newSeq[string](args.len)
  for i, arg in args:
    argv[i] = arg
  var p = startProcess(
    exe,
    workingDir = workDir,
    args = argv,
    env = envTable(extraEnv),
    options = {poUsePath},
  )
  result.stdoutText = drain(p.outputStream)
  result.stderrText = drain(p.errorStream)
  result.code = p.waitForExit()
  p.close()

proc shellUsable(name: string): bool =
  ## `findExe` may return a launcher that does not work.
  if findExe(name).len == 0:
    return false
  let probe =
    case name
    of "bash": @["--noprofile", "--norc", "-c", "exit 0"]
    of "zsh": @["-f", "-c", "exit 0"]
    of "fish": @["--no-config", "-c", "exit 0"]
    of "pwsh": @["-NoProfile", "-Command", "exit 0"]
    of "nu": @["-c", "exit 0"]
    else: return false
  captureArgs(name, probe).code == 0

proc tempPath(tag: string): string =
  inc tempCounter
  getTempDir() / ("nimbra-runtime-" & tag & "-" & $getCurrentProcessId() & "-" &
    $tempCounter & ".txt")

proc outputLines(output: string): seq[string] =
  for line in output.splitLines:
    if line.len > 0:
      result.add line

proc protocolValues(output: string): seq[string] =
  let lines = outputLines(output)
  for i, line in lines:
    if i == lines.len - 1 and line.startsWith(":"):
      continue
    result.add line.split('\t')[0]

proc protocolDirective(output: string): string =
  let lines = outputLines(output)
  if lines.len > 0 and lines[^1].startsWith(":"):
    result = lines[^1]

proc runShell(
    command: string,
    workDir = "",
    extraEnv: seq[(string, string)] = @[],
): Capture =
  let outPath = tempPath("out")
  let errPath = tempPath("err")
  var prefix = ""
  if workDir.len > 0:
    prefix.add "cd " & quoteShell(workDir) & " && "
  for (key, value) in extraEnv:
    prefix.add key & "=" & quoteShell(value) & " "
  let full = prefix & command & " >" & quoteShell(outPath) & " 2>" &
    quoteShell(errPath)
  let (_, code) = execCmdEx(full)
  result.code = code
  result.stdoutText = readFile(outPath)
  result.stderrText = readFile(errPath)
  removeFile(outPath)
  removeFile(errPath)

proc runDemo(
    fx: Fixture,
    args: openArray[string],
    workDir = "",
    marker = "",
    bin = "",
): Capture =
  var extra: seq[(string, string)]
  if marker.len > 0:
    extra.add ("DEMO_MARKER", marker)
  captureArgs(
    if bin.len > 0: bin else: fx.demo, args, workDir = workDir, extraEnv = extra
  )

proc fixture(): Fixture =
  if fixtureReady:
    return fixtureCache
  result.dir = createTempDir("nimbra_", "_runtime").expandFilename
  result.binDir = result.dir / "bin"
  result.workDir = result.dir / "work"
  createDir(result.binDir)
  createDir(result.workDir)
  writeFile(result.workDir / "alpha.rs", "")
  writeFile(result.workDir / "beta.ts", "")
  writeFile(result.workDir / "gamma.txt", "")
  createDir(result.workDir / "subdir")

  result.demo = result.binDir / "demo"
  result.demo2 = result.binDir / "demo2"
  let source = projectRoot / "tests" / "completion_demo_app.nim"
  let nim = getCurrentCompilerExe()
  for (target, extraFlags, cache) in [
    (result.demo, newSeq[string](), result.dir / "cache-demo"),
    (result.demo2, @["-d:withUserCompletion"], result.dir / "cache-demo2"),
  ]:
    var args = @["c", "--hints:off"]
    args.add extraFlags
    args.add "--nimcache:" & cache
    args.add "-o:" & target
    args.add source
    let capture = captureArgs(nim, args, workDir = projectRoot)
    if capture.code != 0:
      echo capture.stdoutText
      echo capture.stderrText
      raise newException(IOError, "could not build the completion fixture")
  fixtureCache = result
  fixtureReady = true
  fixtureCache

proc freshMarker(fx: Fixture): string =
  result = fx.dir / ("marker-" & $tempCounter & ".txt")
  inc tempCounter
  if fileExists(result):
    removeFile(result)

proc shellPath(fx: Fixture): string =
  fx.binDir & $PathSep & getEnv("PATH")

# ---------------------------------------------------------------- bash ----

type
  BashReply = object
    values, opts: seq[string]

proc bashReply(
    fx: Fixture, compLine: string, compPoint = -1, fallbackWords = "", cword = -1
): BashReply =
  let script = fx.dir / "completion.bash"
  let scriptOut = runDemo(fx, ["completion", "bash"])
  check scriptOut.code == 0
  writeFile(script, scriptOut.stdoutText)
  let point = if compPoint < 0: compLine.len else: compPoint
  var probe = "_MOCK_COMPOPTS=()\ncompopt() { _MOCK_COMPOPTS+=(\"$*\"); }\n"
  probe.add "source " & quoteShell(script) & "\n"
  if fallbackWords.len > 0:
    probe.add "COMP_LINE=\n"
    probe.add "COMP_WORDS=(" & fallbackWords & ")\n"
    probe.add "COMP_CWORD=" & $cword & "\n"
  else:
    probe.add "COMP_LINE=" & quoteShell(compLine) & "\n"
    probe.add "COMP_POINT=" & $point & "\n"
  probe.add "_demo_completion\n"
  probe.add "for r in \"${COMPREPLY[@]}\"; do printf 'R:%s\\n' \"$r\"; done\n"
  probe.add "for o in \"${_MOCK_COMPOPTS[@]}\"; do printf 'O:%s\\n' \"$o\"; done\n"
  let capture = runShell(
    "bash --noprofile --norc -c " & quoteShell(probe),
    workDir = fx.workDir,
    extraEnv = @[("PATH", shellPath(fx))],
  )
  check capture.code == 0
  for line in outputLines(capture.stdoutText):
    if line.startsWith("R:"):
      result.values.add line[2 .. ^1]
    elif line.startsWith("O:"):
      result.opts.add line[2 .. ^1]

# ----------------------------------------------------------------- zsh ----

type
  ZshReply = object
    values, descriptions, compadds, files: seq[string]

proc zshReply(fx: Fixture, words, current: string): ZshReply =
  let script = fx.dir / "completion.zsh"
  let scriptOut = runDemo(fx, ["completion", "zsh"])
  check scriptOut.code == 0
  writeFile(script, scriptOut.stdoutText)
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
source """ & quoteShell(script) & "\nwords=(" & words & ")\nCURRENT=" & current &
    "\n_demo_completion\n"
  let capture = runShell(
    "zsh -f -c " & quoteShell(probe),
    workDir = fx.workDir,
    extraEnv = @[("PATH", shellPath(fx))],
  )
  check capture.code == 0
  for line in outputLines(capture.stdoutText):
    if line.startsWith("COMPADD|"):
      result.compadds.add line
    elif line.startsWith("V|"):
      result.values.add line[2 .. ^1]
    elif line.startsWith("D|"):
      result.descriptions.add line[2 .. ^1]
    elif line.startsWith("FILES|"):
      result.files.add line[6 .. ^1]

proc hasFileCall(reply: ZshReply, args: string): bool =
  args in reply.files

# ---------------------------------------------------------------- fish ----

proc fishReply(fx: Fixture, cmdline: string): seq[string] =
  let script = fx.dir / "completion.fish"
  let scriptOut = runDemo(fx, ["completion", "fish"])
  check scriptOut.code == 0
  writeFile(script, scriptOut.stdoutText)
  let probe = "source " & quoteShell(script) & "\ncomplete -C " &
    quoteShell(cmdline) & "\n"
  let capture = runShell(
    "fish --no-config -c " & quoteShell(probe),
    workDir = fx.workDir,
    extraEnv = @[("PATH", shellPath(fx))],
  )
  check capture.code == 0
  outputLines(capture.stdoutText)

proc fishValues(lines: seq[string]): seq[string] =
  for line in lines:
    result.add line.split('\t')[0]

# ------------------------------------------------------------------ nu ----

proc nuComplete(fx: Fixture, line: string): JsonNode =
  let script = fx.dir / "completion.nu"
  let scriptOut = runDemo(fx, ["completion", "nu"])
  check scriptOut.code == 0
  writeFile(script, scriptOut.stdoutText)
  let probe = "source " & quoteShell(script) & "; " & quoteShell(line) &
    " | commandline complete --detailed | to json"
  let capture = runShell(
    "nu -c " & quoteShell(probe),
    workDir = fx.workDir,
    extraEnv = @[("PATH", shellPath(fx))],
  )
  check capture.code == 0
  parseJson(capture.stdoutText.strip)

proc nuPlace(fx: Fixture, line: string): seq[string] =
  let script = fx.dir / "completion.nu"
  let scriptOut = runDemo(fx, ["completion", "nu"])
  check scriptOut.code == 0
  writeFile(script, scriptOut.stdoutText)
  let probe = "source " & quoteShell(script) & "; " & quoteShell(line) &
    " | commandline complete --input | get place.command | to json"
  let capture = runShell(
    "nu -c " & quoteShell(probe),
    workDir = fx.workDir,
    extraEnv = @[("PATH", shellPath(fx))],
  )
  check capture.code == 0
  for item in parseJson(capture.stdoutText.strip):
    result.add item.getStr

proc nuValues(items: JsonNode): seq[string] =
  for item in items:
    if item.hasKey("value"):
      result.add item["value"].getStr

proc nuDescriptions(items: JsonNode): seq[string] =
  for item in items:
    if item.hasKey("description"):
      result.add item["description"].getStr

# ---------------------------------------------------------------- pwsh ----

proc quotePs(s: string): string =
  "'" & s.replace("'", "''") & "'"

proc pwshComplete(fx: Fixture, line: string): seq[tuple[text, tooltip: string]] =
  let script = fx.dir / "completion.ps1"
  let scriptOut = runDemo(fx, ["completion", "pwsh"])
  check scriptOut.code == 0
  writeFile(script, scriptOut.stdoutText)
  let probe = "& { . " & quotePs(script) & "; $line = " & quotePs(line) &
    "; $r = TabExpansion2 -inputScript $line -cursorColumn $line.Length; " &
    "$r.CompletionMatches | ForEach-Object { \"$($_.CompletionText)`t$($_.ToolTip)\" } }"
  let capture = captureArgs(
    "pwsh",
    @["-NoProfile", "-Command", probe],
    workDir = fx.workDir,
    extraEnv = @[("PATH", shellPath(fx))],
  )
  check capture.code == 0
  for line in outputLines(capture.stdoutText):
    let parts = line.split('\t')
    result.add (parts[0], if parts.len > 1: parts[1] else: "")

# ------------------------------------------------------- in-process API ----

proc render(r: CompletionResult): string =
  let path = tempPath("render")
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

suite "completion runtime: in-process protocol":
  test "completeForContext uses the real fixture tree":
    let root = buildDemoRoot()
    let env = completeForContext(root, @["deploy", "--env", ""])
    check env.items.len == 3
    check env.items[0] == completion("dev", "development")
    check cdNoFileComp in env.directives

    let ext = completeForContext(root, @["serve", "--ext", ""])
    check ext.items.len == 0
    check ext.fileExts == @["rs", "ts"]
    check render(ext) == ":ext=rs,ts\n"

  test "writeCompletion prints the protocol":
    let root = buildDemoRoot()
    let r = completeForContext(root, @["checkout", ""])
    check render(r) ==
      "main\tmain branch\n" &
      "feature/login\tfeature branch\n" &
      "release branch\tbranch with a space\n" &
      ":colon-branch\tbranch starting with a colon\n" &
      "Dev\tcapitalized branch\n" &
      ":nofile,nospace\n"

  test "runComplete keeps the exit code at zero and sends errors to stderr":
    let root = buildDemoRoot()
    let captured = runCaptured(root, @["boom", ""])
    check captured.code == 0
    check captured.stdoutText == ":error\n"
    check "boom callback" in captured.stderrText

suite "completion runtime: binary protocol":
  test "__complete lists the commands and aliases":
    let fx = fixture()
    let r = runDemo(fx, ["__complete", ""])
    check r.code == 0
    check "preset\tselect a preset" in r.stdoutText
    check "deploy\tdeploy a release" in r.stdoutText
    check "d\tdeploy a release" in r.stdoutText
    check "secret" notin r.stdoutText
    check "old" notin r.stdoutText
    check protocolDirective(r.stdoutText) == ":nofile"

  test "__complete offers flag values and descriptions":
    let fx = fixture()
    let r = runDemo(fx, ["__complete", "deploy", "--env", ""])
    check r.code == 0
    check protocolValues(r.stdoutText) == @["dev", "stage", "prod"]
    check "dev\tdevelopment" in r.stdoutText
    check protocolDirective(r.stdoutText) == ":nofile"

    let eq = runDemo(fx, ["__complete", "deploy", "--env=de"])
    check protocolValues(eq.stdoutText) ==
      @["--env=dev", "--env=stage", "--env=prod"]

    let alias = runDemo(fx, ["__complete", "d", "--env", ""])
    check protocolValues(alias.stdoutText) == @["dev", "stage", "prod"]

  test "__complete offers positional callbacks and filters":
    let fx = fixture()
    let r = runDemo(fx, ["__complete", "checkout", ""])
    check r.code == 0
    check protocolValues(r.stdoutText) == @[
      "main", "feature/login", "release branch", ":colon-branch", "Dev"
    ]
    check "feature/login\tfeature branch" in r.stdoutText
    check protocolDirective(r.stdoutText) == ":nofile,nospace"

    let files = runDemo(fx, ["__complete", "serve", "--config", ""])
    check files.stdoutText == ":files\n"
    let dirs = runDemo(fx, ["__complete", "serve", "--dir", ""])
    check dirs.stdoutText == ":dirs\n"
    let ext = runDemo(fx, ["__complete", "serve", "--ext", ""])
    check ext.stdoutText == ":ext=rs,ts\n"

  test "__complete resolves hidden and deprecated commands":
    let fx = fixture()
    let hidden = runDemo(fx, ["__complete", "secret", ""])
    check protocolValues(hidden.stdoutText) == @["classified"]
    let old = runDemo(fx, ["__complete", "old", ""])
    check protocolValues(old.stdoutText) == @["legacy"]

  test "__complete reports a failing callback with code zero":
    let fx = fixture()
    let r = runDemo(fx, ["__complete", "boom", ""])
    check r.code == 0
    check r.stdoutText == ":error\n"
    check "boom callback" in r.stderrText

  test "__complete never runs handlers":
    let fx = fixture()
    let marker = freshMarker(fx)
    for args in [
      @["__complete", ""],
      @["__complete", "run", ""],
      @["__complete", "deploy", "--env", ""],
      @["__complete", "serve", ""],
      @["__complete", "completion", ""],
    ]:
      let r = runDemo(fx, args, marker = marker)
      check r.code == 0
      check not fileExists(marker)
    check runDemo(fx, ["run"], marker = marker).code == 0
    check fileExists(marker)

suite "completion runtime: built-in command":
  test "completion prints a script and does not run handlers":
    let fx = fixture()
    let marker = freshMarker(fx)
    let r = runDemo(fx, ["completion", "bash"], marker = marker)
    check r.code == 0
    check r.stdoutText.startsWith("# bash completion for demo")
    check r.stdoutText.contains("__complete")
    check r.stderrText.len == 0
    check not fileExists(marker)

  test "completion without an argument exits 2 with usage on stderr":
    let fx = fixture()
    let r = runDemo(fx, ["completion"])
    check r.code == 2
    check r.stdoutText.len == 0
    check "usage: demo completion" in r.stderrText

  test "completion --help exits 0 and writes to stdout":
    let fx = fixture()
    let r = runDemo(fx, ["completion", "--help"])
    check r.code == 0
    check "Generate a shell completion script for demo" in r.stdoutText
    check r.stderrText.len == 0

  test "an unknown shell exits 2 with a message":
    let fx = fixture()
    let r = runDemo(fx, ["completion", "tcsh"])
    check r.code == 2
    check "unknown shell: tcsh" in r.stderrText

  test "__complete exits zero for every request":
    let fx = fixture()
    for args in [
      @["__complete"],
      @["__complete", "--bogus"],
      @["__complete", "boom", ""],
      @["__complete", "serve", "--config", ""],
    ]:
      check runDemo(fx, args).code == 0

suite "completion runtime: user completion":
  test "a user completion command overrides the built-in one":
    let fx = fixture()
    let marker = freshMarker(fx)
    let r = runDemo(
      fx, ["completion", "bash"], marker = marker, bin = fx.demo2
    )
    check r.code == 0
    check r.stdoutText == "user completion ran\n"
    check "# bash completion" notin r.stdoutText
    check readFile(marker).strip == "user-completion"

  test "__complete stays reserved with a user completion command":
    let fx = fixture()
    let marker = freshMarker(fx)
    let r = runDemo(
      fx, ["__complete", "deploy", "--env", "de"], marker = marker,
      bin = fx.demo2,
    )
    check r.code == 0
    check protocolValues(r.stdoutText) == @["dev", "stage", "prod"]
    check not fileExists(marker)
    let root = runDemo(fx, ["__complete", ""], marker = marker, bin = fx.demo2)
    check root.code == 0
    check "completion" in root.stdoutText
    check "bash" notin root.stdoutText
    check not fileExists(marker)

suite "completion runtime: bash":
  test "COMP_LINE and COMP_POINT drive values":
    if not shellUsable("bash"):
      skip()
    else:
      let fx = fixture()
      check bashReply(fx, "demo deploy --env ").values ==
        @["dev", "stage", "prod"]
      check bashReply(fx, "demo preset ").values ==
        @["fast", "safe", "custom"]
      check bashReply(fx, "demo d --env ").values ==
        @["dev", "stage", "prod"]

  test "COMP_WORDS is the fallback when COMP_LINE is empty":
    if not shellUsable("bash"):
      skip()
    else:
      let fx = fixture()
      let reply = bashReply(
        fx, "", fallbackWords = "demo deploy --env \"\"", cword = 3
      )
      check reply.values == @["dev", "stage", "prod"]

  test "--flag= and COMPREPLY filtering":
    if not shellUsable("bash"):
      skip()
    else:
      let fx = fixture()
      check bashReply(fx, "demo deploy --env=de").values == @["--env=dev"]
      check bashReply(fx, "demo checkout fea").values == @["feature/login"]

  test "double dash and long flag prefixes":
    if not shellUsable("bash"):
      skip()
    else:
      let fx = fixture()
      let flags = bashReply(fx, "demo --").values
      check "--help" in flags
      check "--version" in flags
      let after = bashReply(fx, "demo -- ")
      check not after.values.anyIt(it.startsWith("--"))
      check "-o default" in after.opts

  test "spaces and a leading colon survive the protocol":
    if not shellUsable("bash"):
      skip()
    else:
      let fx = fixture()
      let values = bashReply(fx, "demo checkout ").values
      check "release\\ branch" in values
      check ":colon-branch" in values
      check "Dev" in values

  test "file fallbacks follow nofile, files, dirs, and ext":
    if not shellUsable("bash"):
      skip()
    else:
      let fx = fixture()
      let envReply = bashReply(fx, "demo deploy --env ")
      check "alpha.rs" notin envReply.values
      check "-o default" notin envReply.opts

      let files = bashReply(fx, "demo serve --config al").values
      check "alpha.rs" in files

      let dirs = bashReply(fx, "demo serve --dir su").values
      check "subdir" in dirs

      let ext = bashReply(fx, "demo serve --ext ").values
      check "alpha.rs" in ext
      check "beta.ts" in ext
      check "gamma.txt" notin ext

suite "completion runtime: zsh":
  test "compadd receives values and descriptions":
    if not shellUsable("zsh"):
      skip()
    else:
      let fx = fixture()
      let reply = zshReply(fx, "demo deploy --env ''", "4")
      check reply.values == @["dev", "stage", "prod"]
      check reply.descriptions == @["development", "staging", "production"]
      check reply.compadds.len == 1
      check not hasFileCall(reply, "")

  test "compadd -S '' is used for a nospace list":
    if not shellUsable("zsh"):
      skip()
    else:
      let fx = fixture()
      let reply = zshReply(fx, "demo checkout ''", "3")
      check reply.values == @[
        "main", "feature/login", "release branch", ":colon-branch", "Dev"
      ]
      check reply.compadds.len == 1
      check "nospace=1" in reply.compadds[0]

  test "--flag= keeps the prefix and skips the file fallback":
    if not shellUsable("zsh"):
      skip()
    else:
      let fx = fixture()
      # zsh itself filters `compadd` entries against the current word; the
      # script must only add the prefix and refuse the file fallback.
      let reply = zshReply(fx, "demo deploy --env=de", "3")
      check reply.values == @["--env=dev", "--env=stage", "--env=prod"]
      check reply.descriptions ==
        @["development", "staging", "production"]
      check reply.files.len == 0

  test "_files, _files -/, and _files -g follow the directives":
    if not shellUsable("zsh"):
      skip()
    else:
      let fx = fixture()
      let files = zshReply(fx, "demo serve --config ''", "4")
      check hasFileCall(files, "")

      let dirs = zshReply(fx, "demo serve --dir ''", "4")
      check hasFileCall(dirs, "-/")

      let ext = zshReply(fx, "demo serve --ext ''", "4")
      check hasFileCall(ext, "-g *.(rs|ts)")

suite "completion runtime: fish":
  test "complete -C shows values and descriptions":
    if not shellUsable("fish"):
      skip()
    else:
      let fx = fixture()
      let lines = fishReply(fx, "demo deploy --env ")
      check fishValues(lines) == @["dev", "stage", "prod"]
      check "dev\tdevelopment" in lines
      check "stage\tstaging" in lines

  test "--flag= is a full token":
    if not shellUsable("fish"):
      skip()
    else:
      let fx = fixture()
      check fishValues(fishReply(fx, "demo deploy --env=de")) == @["--env=dev"]

  test "paths and directories use the fish helpers":
    if not shellUsable("fish"):
      skip()
    else:
      let fx = fixture()
      check "alpha.rs" in fishValues(fishReply(fx, "demo serve --config al"))
      check "subdir/" in fishValues(fishReply(fx, "demo serve --dir su"))
      let ext = fishValues(fishReply(fx, "demo serve --ext "))
      check "alpha.rs" in ext
      check "beta.ts" in ext
      check "gamma.txt" notin ext

suite "completion runtime: pwsh":
  test "TabExpansion2 returns values with descriptions":
    if not shellUsable("pwsh"):
      skip()
    else:
      let fx = fixture()
      let matches = pwshComplete(fx, "demo deploy --env de")
      check ("dev", "development") in matches

  test "filtering is case-insensitive":
    if not shellUsable("pwsh"):
      skip()
    else:
      let fx = fixture()
      let matches = pwshComplete(fx, "demo checkout de")
      check "Dev" in matches.mapIt(it.text)

  test "the file fallback works":
    if not shellUsable("pwsh"):
      skip()
    else:
      let fx = fixture()
      let matches = pwshComplete(fx, "demo serve --config al")
      # `CompleteFilename` may keep a `./` prefix, and Windows uses `.\`.
      let texts = matches.mapIt(it.text.replace('\\', '/'))
      check texts.anyIt(it == "alpha.rs" or it == "./alpha.rs")

suite "completion runtime: nu":
  test "commandline complete returns value/description records":
    if not shellUsable("nu"):
      skip()
    else:
      let fx = fixture()
      let items = nuComplete(fx, "demo deploy --env de")
      check nuValues(items) == @["dev"]
      check nuDescriptions(items) == @["development"]

  test "place.command includes the current word":
    if not shellUsable("nu"):
      skip()
    else:
      let fx = fixture()
      let place = nuPlace(fx, "demo deploy --env de")
      check place.len > 0
      check place[^1] == "de"
      check "deploy" in place.join(" ")

  test "the directive line is not offered":
    if not shellUsable("nu"):
      skip()
    else:
      let fx = fixture()
      let values = nuValues(nuComplete(fx, "demo deploy --env "))
      check "dev" in values
      check "stage" in values
      check ":nofile" notin values

  test "file fallback and extension filtering":
    if not shellUsable("nu"):
      skip()
    else:
      let fx = fixture()
      check "alpha.rs" in nuValues(nuComplete(fx, "demo serve --config al"))
      check "subdir/" in nuValues(nuComplete(fx, "demo serve --dir su"))
      let ext = nuValues(nuComplete(fx, "demo serve --ext "))
      check "alpha.rs" in ext
      check "beta.ts" in ext
      check "gamma.txt" notin ext

  test "values with spaces and colons survive parsing":
    if not shellUsable("nu"):
      skip()
    else:
      let fx = fixture()
      let items = nuComplete(fx, "demo checkout ")
      let values = nuValues(items)
      check "release branch" in values
      check ":colon-branch" in values
      check "branch with a space" in nuDescriptions(items)
