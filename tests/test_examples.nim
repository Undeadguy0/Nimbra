## Собирает примеры из `examples/` и гоняет их как отдельный процесс.
## Builds the examples from `examples/` and runs them as a separate process.

import std/os
import std/osproc
import std/streams
import std/strutils
import std/unittest

const
  root = currentSourcePath().parentDir.parentDir
  exampleNames = [
    "hello",
    "notes",
    "complete",
    "errors",
    "hooks_async",
    "paths",
    "config",
    "simple_calc",
  ]

proc buildExample(name: string): string =
  ## Возвращает путь к бинарнику. Собирает во временный каталог, не в дерево.
  ## Returns the binary path. Builds into a temp dir, not into the tree.
  let
    src = root / "examples" / name / "src" / (name & ".nim")
    outDir = getTempDir() / "nimbra-examples"
    bin = outDir / name
  createDir(outDir)
  let cmd = quoteShellCommand([
    getCurrentCompilerExe(), "c", "--hints:off", "--verbosity:0",
    "--path:" & (root / "src"), "--nimcache:" & (outDir / ("cache-" & name)),
    "-o:" & bin, src,
  ])
  let (output, code) = execCmdEx(cmd)
  if code != 0:
    echo output
  doAssert code == 0, "example " & name & " does not build"
  bin

proc run(bin: string, args: openArray[string]): tuple[stdout, stderr: string, code: int] =
  let p = startProcess(bin, args = args, options = {})
  let o = p.outputStream.readAll()
  let e = p.errorStream.readAll()
  let c = p.waitForExit()
  p.close()
  (o, e, c)

proc hasLine(output, line: string): bool =
  for l in output.splitLines():
    if l == line:
      return true
  false

var bins: array[exampleNames.len, string]

proc bin(name: string): string =
  for i, n in exampleNames:
    if n == name:
      if bins[i].len == 0:
        bins[i] = buildExample(name)
      return bins[i]
  raiseAssert("unknown example: " & name)

suite "examples build":
  test "all examples build":
    for i, name in exampleNames:
      if bins[i].len == 0:
        bins[i] = buildExample(name)

suite "examples":
  let calc = bin("simple_calc")

  test "simple_calc computes":
    let r = run(calc, ["-o", "Add", "1", "2.5"])
    check r.code == 0
    check r.stdout.strip == "3.5"
    check r.stderr.len == 0

  test "simple_calc reports errors on stderr with nonzero exit":
    let unknown = run(calc, ["--nope", "1"])
    check unknown.code != 0
    check unknown.stdout.len == 0
    check "unknown flag" in unknown.stderr
    let missing = run(calc, ["1"])
    check missing.code != 0
    check "operation" in missing.stderr

  test "simple_calc rejects a number with junk":
    let bad = run(calc, ["-o", "Add", "12abc"])
    check bad.code != 0
    check "12abc" in bad.stderr

  test "simple_calc takes negative numbers and the flag after them":
    let r = run(calc, ["1", "-2.5", "-o", "Add"])
    check r.code == 0
    check r.stdout.strip == "-1.5"

  test "simple_calc has automatic --help":
    let r = run(calc, ["--help"])
    check r.code == 0
    check r.stdout.startsWith("Usage:\n  calc [flags]\n")
    check "-o, --operation <Add|Min|Mul>" in r.stdout
    check "(required)" in r.stdout

suite "example cases":
  test "hello":
    let hello = bin("hello")
    block noArgs:
      let r = run(hello, [])
      check r.code == 0
      check r.stdout.strip == "Hello, world!"
      check r.stderr.len == 0
    block nameArg:
      let r = run(hello, ["Ann"])
      check r.code == 0
      check r.stdout.strip == "Hello, Ann!"
    block loud:
      let r = run(hello, ["-l", "Ann"])
      check r.code == 0
      check r.stdout.strip == "HELLO, ANN!"
    block loudFalse:
      let r = run(hello, ["--loud=false", "Ann"])
      check r.code == 0
      check r.stdout.strip == "Hello, Ann!"
    block tooManyArgs:
      let r = run(hello, ["Ann", "Bob"])
      check r.code == 2
      check r.stdout.len == 0
      check "expected at most 1 positional arguments" in r.stderr
    block help:
      let r = run(hello, ["--help"])
      check r.code == 0
      check "Usage:\n  hello [flags]" in r.stdout
      check "-l, --loud" in r.stdout

  test "notes":
    let notes = bin("notes")
    let data = getTempDir() / "nimbra-examples" / "notes-test.json"
    removeFile(data)
    block addWithTags:
      let r = run(notes, ["--data", data, "add", "--tag=work,home", "buy milk"])
      check r.code == 0
      check r.stdout.strip == """added 1: buy milk ["work","home"]"""
      check r.stderr.len == 0
    block addWithoutTags:
      let r = run(notes, ["--data", data, "add", "call mom"])
      check r.code == 0
      check r.stdout.strip == """added 2: call mom ["untagged"]"""
    block addEmptyTag:
      let r = run(notes, ["--data", data, "add", "--tag=", "quiet note"])
      check r.code == 0
      check r.stdout.strip == """added 3: quiet note []"""
    block listAll:
      let r = run(notes, ["--data", data, "ls"])
      check r.code == 0
      check hasLine(r.stdout, """1: buy milk ["work","home"]""")
      check hasLine(r.stdout, """2: call mom ["untagged"]""")
      check hasLine(r.stdout, """3: quiet note []""")
    block remove:
      let r = run(notes, ["--data", data, "rm", "2"])
      check r.code == 0
      check r.stdout.strip == "removed 2"
    block removeInvalidId:
      let r = run(notes, ["--data", data, "remove", "abc"])
      check r.code == 2
      check r.stdout.len == 0
      check "invalid note id: abc" in r.stderr
    block removeMissing:
      let r = run(notes, ["--data", data, "remove", "999"])
      check r.code == 1
      check r.stdout.len == 0
      check "note not found: 999" in r.stderr
    block dataAfterSubcommand:
      removeFile(data)
      let r = run(notes, ["add", "--data", data, "--tag=work,home", "buy milk"])
      check r.code == 0
      check r.stdout.strip == """added 1: buy milk ["work","home"]"""

  test "complete":
    let complete = bin("complete")
    block completeDeploy:
      let r = run(complete, ["__complete", "deploy", ""])
      check r.code == 0
      check hasLine(r.stdout, "api")
      check hasLine(r.stdout, "web")
      check hasLine(r.stdout, "worker")
      check hasLine(r.stdout, ":nofile")
    block completeEnv:
      let r = run(complete, ["__complete", "deploy", "--env", ""])
      check r.code == 0
      check hasLine(r.stdout, "dev\tlocal development")
      check hasLine(r.stdout, "staging\tpre-production")
      check hasLine(r.stdout, "prod\tproduction")
    block completeStatusPrefix:
      let r = run(complete, ["__complete", "status", "w"])
      check r.code == 0
      check hasLine(r.stdout, "web\tweb frontend")
      check hasLine(r.stdout, "worker\tbackground worker")
      check not hasLine(r.stdout, "api\tAPI service")
    block completeWorkdir:
      let r = run(complete, ["__complete", "deploy", "--workdir", ""])
      check r.code == 0
      check hasLine(r.stdout, ":dirs")
    block completeFormat:
      let r = run(complete, ["__complete", "deploy", "--format", ""])
      check r.code == 0
      check hasLine(r.stdout, "json")
      check hasLine(r.stdout, "yaml")
      check hasLine(r.stdout, "text")
    block deployRun:
      let r = run(complete, ["deploy", "api", "--env", "prod", "--format", "json"])
      check r.code == 0
      check r.stdout.strip == "deploying api env=prod format=json workdir=."
      check r.stderr.len == 0
    block deployBadFormat:
      let r = run(complete, ["deploy", "api", "--format", "xml"])
      check r.code == 2
      check r.stdout.len == 0
      check "format" in r.stderr.toLowerAscii()

  test "errors":
    let errorsBin = bin("errors")
    block raiseCase:
      let r = run(errorsBin, ["raise"])
      check r.code == 1
      check r.stdout.len == 0
      check "boom: raised as an exception" in r.stderr
    block resultCase:
      let r = run(errorsBin, ["result"])
      check r.code == 1
      check r.stdout.len == 0
      check "boom: returned as Result.err" in r.stderr
    block codeCase:
      let r = run(errorsBin, ["code"])
      check r.code == 7
    block unknownCommand:
      let r = run(errorsBin, ["nope"])
      check r.code == 2
      check "unknown command" in r.stderr
    block tryCase:
      let r = run(errorsBin, ["try"])
      check r.code == 0
      let lines = r.stdout.strip().splitLines()
      check lines.len == 4
      check lines[0] == "tryExecute err: caught by tryExecute"
      check lines[1] == "tryExecute exitCode: 1"
      check lines[2] == "tryExecuteCode ok: 7"
      check lines[3] == "usage exitCode: 2"

  test "hooks_async":
    let hooks = bin("hooks_async")
    let r = run(hooks, ["deploy"])
    check r.code == 0
    check r.stderr.len == 0
    let lines = r.stdout.strip().splitLines()
    check lines.len == 4
    check lines[0] == "1. persistent pre  (root)"
    check lines[1] == "2. local pre       (deploy)"
    check lines[2] == "3. run             (async deploy)"
    check lines[3] == "4. persistent post (root)"

  test "paths":
    let pathsBin = bin("paths")
    let base = getTempDir() / "nimbra-examples" / "paths-fixture"
    let dir = base / "work"
    let file = dir / "input.txt"
    let outPath = dir / "result.txt"
    createDir(dir)
    writeFile(file, "hello\n")
    removeFile(outPath)
    block happyPath:
      let r = run(pathsBin, ["--dir", dir, "--file", file, "--out", outPath])
      check r.code == 0
      check r.stderr.len == 0
      check hasLine(r.stdout, "dir:  " & absolutePath(dir))
      check hasLine(r.stdout, "file: " & absolutePath(file))
      check hasLine(r.stdout, "link: (none)")
      check hasLine(r.stdout, "out:  " & absolutePath(outPath))
    block dirMustBeDir:
      let r = run(pathsBin, ["--dir", file, "--file", file, "--out", outPath])
      check r.code == 2
      check "DirPath: not a directory" in r.stderr
    block outMustNotExist:
      let r = run(pathsBin, ["--dir", dir, "--file", file, "--out", file])
      check r.code == 2
      check "FreePath: path already exists" in r.stderr
    block optionalSymlink:
      let link = base / "input.link"
      removeFile(link)
      var created = false
      try:
        createSymlink(file, link)
        created = true
      except CatchableError:
        created = false
      if created:
        let r = run(pathsBin, ["--dir", dir, "--file", file, "--link", link, "--out", outPath])
        check r.code == 0
        check hasLine(r.stdout, "link: " & absolutePath(link))

  test "config":
    let configBin = bin("config")
    let base = getTempDir() / "nimbra-examples" / "config-fixture"
    createDir(base)
    let appJson = base / "app.json"
    let badJson = base / "bad.json"
    let missingJson = base / "nope.json"
    writeFile(appJson, """{"host":"0.0.0.0","port":9000,"verbose":true}""" & "\n")
    writeFile(badJson, "{broken\n")
    removeFile(missingJson)
    block defaults:
      let r = run(configBin, ["serve"])
      check r.code == 0
      check r.stderr.len == 0
      check hasLine(r.stdout, "host=127.0.0.1")
      check hasLine(r.stdout, "port=8080")
      check hasLine(r.stdout, "verbose=false")
      check hasLine(r.stdout, "config=(none)")
    block configFile:
      let r = run(configBin, ["serve", "--config", appJson])
      check r.code == 0
      check hasLine(r.stdout, "host=0.0.0.0")
      check hasLine(r.stdout, "port=9000")
      check hasLine(r.stdout, "verbose=true")
      check hasLine(r.stdout, "config=" & appJson)
    block cliOverrides:
      let r = run(configBin, ["serve", "--config", appJson, "--port", "9090", "--verbose=false"])
      check r.code == 0
      check hasLine(r.stdout, "host=0.0.0.0")
      check hasLine(r.stdout, "port=9090")
      check hasLine(r.stdout, "verbose=false")
    block missingConfig:
      let r = run(configBin, ["serve", "--config", missingJson])
      check r.code == 1
      check "config file not found" in r.stderr
    block badConfig:
      let r = run(configBin, ["serve", "--config", badJson])
      check r.code == 1
      check "config file is invalid" in r.stderr
