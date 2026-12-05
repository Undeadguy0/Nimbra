## Help и version идут в root.out, ошибки executeOrQuit — в root.err.
## Help and version go to root.out, executeOrQuit errors go to root.err.

import std/os
import std/osproc
import std/streams
import std/strutils
import std/unittest
import nimbra

const rootDir = currentSourcePath().parentDir.parentDir

proc runBin(bin: string, args: openArray[string]): tuple[stdout, stderr: string, code: int] =
  let p = startProcess(bin, args = args, options = {})
  let o = p.outputStream.readAll()
  let e = p.errorStream.readAll()
  let c = p.waitForExit()
  p.close()
  (o, e, c)

proc buildSilent(): string =
  let
    outDir = getTempDir() / "nimbra-silent"
    bin = outDir / "silent_app"
  createDir(outDir)
  let cmd = quoteShellCommand([
    getCurrentCompilerExe(), "c", "--hints:off", "--verbosity:0",
    "--path:" & (rootDir / "src"), "--nimcache:" & (outDir / "cache"),
    "-o:" & bin, rootDir / "tests" / "silent_app.nim",
  ])
  let (output, code) = execCmdEx(cmd)
  if code != 0:
    echo output
  doAssert code == 0
  bin

suite "output streams":
  test "help is written to root.out":
    let path = getTempDir() / "nimbra-out-help.txt"
    let cmd = newCommand("app", help = "demo")
    let f = open(path, fmWrite)
    cmd.out = f
    cmd.execute(@["--help"])
    f.flushFile()
    f.close()
    check "Usage:" in readFile(path)
    removeFile(path)

  test "version is written to root.out":
    let path = getTempDir() / "nimbra-out-ver.txt"
    let cmd = newCommand("app")
    cmd.version = "1.2.3"
    let f = open(path, fmWrite)
    cmd.out = f
    cmd.execute(@["--version"])
    f.flushFile()
    f.close()
    check readFile(path) == "app 1.2.3\n"
    removeFile(path)

  test "a child out stream is not used":
    let
      rootPath = getTempDir() / "nimbra-out-root.txt"
      childPath = getTempDir() / "nimbra-out-child.txt"
      root = newCommand("app")
      child = newCommand("child", help = "the child")
    root.add child
    let rootFile = open(rootPath, fmWrite)
    let childFile = open(childPath, fmWrite)
    root.out = rootFile
    child.out = childFile
    root.execute(@["child", "--help"])
    rootFile.flushFile()
    childFile.flushFile()
    rootFile.close()
    childFile.close()
    check "Usage:" in readFile(rootPath)
    check readFile(childPath) == ""
    removeFile(rootPath)
    removeFile(childPath)

  test "printError writes the line and returns the exit code":
    let path = getTempDir() / "nimbra-out-err.txt"
    let f = open(path, fmWrite)
    check printError(newCliError("boom"), "app: ", f) == 1
    f.flushFile()
    f.close()
    check readFile(path) == "app: boom\n"
    let f2 = open(path, fmWrite)
    let unknown = newUnknownCommandError("serv", "app", @["serve"])
    check printError(unknown, "", f2) == 2
    f2.flushFile()
    f2.close()
    check "unknown command 'serv'" in readFile(path)
    removeFile(path)

  test "executeCode without help or version leaves out empty":
    let path = getTempDir() / "nimbra-out-empty.txt"
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]) = discard
    let f = open(path, fmWrite)
    cmd.out = f
    check cmd.executeCode(@[]) == 0
    f.flushFile()
    f.close()
    check readFile(path) == ""
    removeFile(path)

suite "silenceErrors":
  let bin = buildSilent()

  test "silenceErrors keeps the exit code and prints nothing":
    let r = runBin(bin, ["nope"])
    check r.code == 2
    check r.stderr == ""
    check r.stdout == ""
