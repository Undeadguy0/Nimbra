## Автоматические -h/--help и -V/--version, текст help.
## Automatic -h/--help and -V/--version, help text.
##
## Тексты сверяются побайтово. / Texts are compared byte for byte.

import std/options
import std/os
import std/osproc
import std/streams
import std/strutils
import std/unittest
import results
import nimbra

const root = currentSourcePath().parentDir.parentDir

type Mode = enum
  Fast
  Slow

proc lines(ls: openArray[string]): string =
  ls.join("\n") & "\n"

var
  only: seq[string]
  dry = false
  port = 0
  who = ""
  mode = Fast

proc sample(): Command =
  let
    theme = newCommand("theme", help = "switch desktop appearance presets")
    list = newCommand("list", help = "list presets", aliases = @["ls"])
    setc = newCommand("set", help = "activate a preset")
    serve = newCommand("serve", help = "start the server")
  theme.version = "0.3.0"
  theme.epilog = "Exit codes: 0 ok, 1 failure, 2 usage error"
  setc.argsHint = "<preset>"
  setc.addFlag("only", only, sep = some(','), help = "comma-separated parts")
  setc.addFlag("dry-run", dry, short = some('n'), help = "print what would happen")
  serve.addFlag("port", port, short = some('p'), aliases = @["listen"],
                default = some(8080), help = "port to listen on")
  serve.addFlag("name", who, required = true, help = "who")
  serve.addFlag("mode", mode)
  theme.add list
  theme.add setc
  theme.add serve
  theme

const
  rootHelp = @[
    "switch desktop appearance presets",
    "",
    "Usage:",
    "  theme <command> [flags]",
    "",
    "Commands:",
    "  list, ls  list presets",
    "  set       activate a preset",
    "  serve     start the server",
    "",
    "Flags:",
    "  -h, --help     show this help",
    "  -V, --version  print version",
    "",
    "Exit codes: 0 ok, 1 failure, 2 usage error",
  ].join("\n") & "\n"
  setHelp = @[
    "activate a preset",
    "",
    "Usage:",
    "  theme set [flags] <preset>",
    "",
    "Flags:",
    "      --only <string,...>  comma-separated parts",
    "  -n, --dry-run            print what would happen",
    "  -h, --help               show this help",
  ].join("\n") & "\n"
  serveHelp = @[
    "start the server",
    "",
    "Usage:",
    "  theme serve [flags]",
    "",
    "Flags:",
    "  -p, --port, --listen <int>  port to listen on (default: 8080)",
    "      --name <string>         who (required)",
    "      --mode <Fast|Slow>",
    "  -h, --help                  show this help",
  ].join("\n") & "\n"
  bareHelp = @[
    "Usage:",
    "  tool [flags]",
    "",
    "Flags:",
    "  -h, --help  show this help",
  ].join("\n") & "\n"

suite "help text":
  test "root: commands with aliases, auto flags, epilog":
    check sample().helpText() == rootHelp

  test "subcommand: args hint, separator hint, no version line":
    check sample().helpText(@["set"]) == setHelp

  test "aliases, default, required and enum hint":
    check sample().helpText(@["serve"]) == serveHelp

  test "no help text, no version, no epilog":
    check newCommand("tool").helpText() == bareHelp

  test "helpText by alias, unknown name raises":
    check sample().helpText(@["ls"]).startsWith("list presets\n")
    expect CliError:
      discard sample().helpText(@["nope"])

  test "own help or h flag is not shadowed":
    var help = false
    var h = 0
    let cmd = newCommand("app")
    cmd.addFlag("help", help)
    cmd.addFlag("hh", h, short = some('h'))
    check cmd.helpText() == lines([
      "Usage:", "  app [flags]", "", "Flags:",
      "      --help", "  -h, --hh <int>",
    ])
    check cmd.parse(@["--help", "-h", "3"]).help == false
    check help
    check h == 3

suite "help request":
  test "flags anywhere, no callbacks, no required check, no hooks":
    var ran = false
    let theme = sample()
    theme.setPersistentPreRun proc(args: seq[string]) =
      ran = true
    for argv in [@["--help"], @["-h"], @["serve", "--help"], @["serve", "-h", "--name"],
                 @["serve", "x", "-h"], @["serve", "--mode", "Bogus", "-h"],
                 @["serve", "--nope", "--help"]]:
      let parsed = theme.parse(argv)
      check parsed.help
    check theme.tryExecute(@["serve", "--help"]).isOk
    check ran == false
    check who == ""
    let path = theme.parse(@["serve", "-h"]).path
    check path[^1].name == "serve"
    check theme.parse(@["--help"]).path.len == 1

  test "after -- and as a flag value they are plain":
    var name = ""
    let cmd = newCommand("app")
    cmd.addFlag("name", name)
    let after = cmd.parse(@["--", "-h", "--help"])
    check after.help == false
    check after.args == @["-h", "--help"]
    let value = cmd.parse(@["--name", "-h"])
    check value.help == false
    check name == "-h"

  test "version only on a root with version set":
    let theme = sample()
    check theme.parse(@["-V"]).version
    check theme.parse(@["--version"]).version
    check theme.versionText() == "theme 0.3.0\n"
    check theme.tryExecute(@["serve", "--version"]).error of ParsingFlagError
    check theme.tryExecute(@["serve", "-V"]).error of ParsingFlagError
    let plain = newCommand("app")
    check plain.tryExecute(@["-V"]).error of ParsingFlagError
    check newCommand("app").versionText() == ""

  test "help wins over version, version skips flag parsing":
    let theme = sample()
    let both = theme.parse(@["-V", "-h"])
    check both.help
    check both.version == false

  test "unrunnable command wants help":
    let theme = sample()
    check theme.parse(@[]).help == false
    check theme.parse(@[]).wantsHelp
    theme.setRun proc(args: seq[string]) = discard
    check not theme.parse(@[]).wantsHelp
    let leaf = newCommand("leaf")
    check leaf.parse(@[]).wantsHelp
    check leaf.parse(@["x"]).wantsHelp
    let parent = newCommand("p")
    parent.add newCommand("c")
    check not parent.parse(@["x"]).wantsHelp
    let failed = parent.tryExecute(@["x"])
    check failed.error of UnknownCommandError
    check (ref UnknownCommandError)(failed.error).word == "x"

  test "required flag does not block help of an unrunnable command":
    var
      ran = false
      need = 0
    let parent = newCommand("p")
    parent.add newCommand("c")
    parent.addFlag("need", need, required = true)
    parent.setPreRun proc(args: seq[string]) =
      ran = true
    check parent.tryExecute(@[]).isOk
    check ran == false
    let leaf = newCommand("leaf")
    leaf.addFlag("need", need, required = true)
    check leaf.tryExecute(@["x"]).isOk
    let runnable = newCommand("run")
    runnable.setRun proc(args: seq[string]) = discard
    runnable.addFlag("need", need, required = true)
    check runnable.tryExecute(@[]).error of MissingFlagError

suite "flag hints":
  test "argHint for enum lists the values":
    check argHint(Mode) == "Fast|Slow"

proc buildDemo(): string =
  let
    outDir = getTempDir() / "nimbra-exit"
    bin = outDir / "exit_demo_app"
  createDir(outDir)
  let cmd = quoteShellCommand([
    getCurrentCompilerExe(), "c", "--hints:off", "--verbosity:0",
    "--path:" & (root / "src"), "--nimcache:" & (outDir / "cache-help"),
    "-o:" & bin, root / "tests" / "exit_demo_app.nim",
  ])
  let (output, code) = execCmdEx(cmd)
  if code != 0:
    echo output
  doAssert code == 0
  bin

proc runDemo(bin: string, args: openArray[string]): tuple[stdout, stderr: string, code: int] =
  let p = startProcess(bin, args = args, options = {})
  let o = p.outputStream.readAll()
  let e = p.errorStream.readAll()
  let c = p.waitForExit()
  p.close()
  (o, e, c)

suite "help in a process":
  let bin = buildDemo()
  const demoHelp = lines([
    "demo application", "",
    "Usage:", "  demo <command> [flags]", "",
    "Commands:",
    "  boom  fail with code 3",
    "  code  exit with code 4",
    "  need  needs a flag",
    "  fine  print fine", "",
    "Flags:",
    "  -h, --help     show this help",
    "  -V, --version  print version", "",
    "Run `demo <command> --help` for details.",
  ])

  test "--help prints to stdout and exits 0":
    for flag in ["--help", "-h"]:
      let r = runDemo(bin, [flag])
      check r.code == 0
      check r.stdout == demoHelp
      check r.stderr == ""

  test "bare root shows help":
    let r = runDemo(bin, [])
    check r.code == 0
    check r.stdout == demoHelp

  test "subcommand help beats the required flag":
    let r = runDemo(bin, ["need", "--help"])
    check r.code == 0
    check r.stdout == lines([
      "needs a flag", "",
      "Usage:", "  demo need [flags]", "",
      "Flags:",
      "  -n, --n <int>  (required)",
      "  -h, --help     show this help",
    ])

  test "version":
    let r = runDemo(bin, ["--version"])
    check r.code == 0
    check r.stdout == "demo 1.2.3\n"
    check runDemo(bin, ["-V"]).stdout == "demo 1.2.3\n"

  test "bool forms of help and version":
    let fineHelp = lines([
      "print fine", "",
      "Usage:", "  demo fine [flags]", "",
      "Flags:",
      "  -h, --help  show this help",
    ])
    let off = runDemo(bin, ["fine", "--help=false"])
    check off.code == 0
    check off.stdout == "fine\n"
    check off.stderr == ""
    let on = runDemo(bin, ["fine", "--help=true"])
    check on.code == 0
    check on.stdout == fineHelp
    let bad = runDemo(bin, ["fine", "--help=maybe"])
    check bad.code == 2
    check "Error parsing flag --help from 'maybe'" in bad.stderr
    let skipVer = runDemo(bin, ["--version=false", "fine"])
    check skipVer.code == 0
    check skipVer.stdout == "fine\n"
    check skipVer.stderr == ""
    let ver = runDemo(bin, ["--version=true"])
    check ver.code == 0
    check ver.stdout == "demo 1.2.3\n"
    let badVer = runDemo(bin, ["--version=maybe"])
    check badVer.code == 2
    check "Error parsing flag --version from 'maybe'" in badVer.stderr

proc buildNoRun(): string =
  let
    outDir = getTempDir() / "nimbra-norun"
    bin = outDir / "no_run_app"
  createDir(outDir)
  let cmd = quoteShellCommand([
    getCurrentCompilerExe(), "c", "--hints:off", "--verbosity:0",
    "--path:" & (root / "src"), "--nimcache:" & (outDir / "cache-norun"),
    "-o:" & bin, root / "tests" / "no_run_app.nim",
  ])
  let (output, code) = execCmdEx(cmd)
  if code != 0:
    echo output
  doAssert code == 0
  bin

suite "unrunnable command in a process":
  let bin = buildNoRun()
  const
    appHelp = lines([
      "app help", "",
      "Usage:", "  app <command> [flags]", "",
      "Commands:",
      "  leaf   leaf help",
      "  group  group help",
      "  run    run help", "",
      "Flags:",
      "  -h, --help  show this help",
    ])
    leafHelp = lines([
      "leaf help", "",
      "Usage:", "  app leaf [flags]", "",
      "Flags:",
      "  -h, --help  show this help",
    ])
    groupHelp = lines([
      "group help", "",
      "Usage:", "  app group <command> [flags]", "",
      "Commands:",
      "  real  real help", "",
      "Flags:",
      "  -h, --help  show this help",
    ])

  test "bare root, leaf and group print help":
    let bare = runDemo(bin, [])
    check bare.code == 0
    check bare.stderr == ""
    check bare.stdout == appHelp
    check runDemo(bin, ["leaf"]).stdout == leafHelp
    check runDemo(bin, ["leaf", "x"]).stdout == leafHelp
    check runDemo(bin, ["leaf", "x"]).code == 0
    check runDemo(bin, ["group"]).stdout == groupHelp

  test "unknown child is still an error, runnable child runs":
    let unknown = runDemo(bin, ["group", "nope"])
    check unknown.code == 2
    check unknown.stdout == ""
    check unknown.stderr ==
      "app: error: unknown command 'nope' for 'group'; available: real\n"
    let ran = runDemo(bin, ["run"])
    check ran.code == 0
    check ran.stdout == "ran\n"
    check ran.stderr == ""
