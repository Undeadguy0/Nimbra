## --help/--version как bool-флаги: =, кластеры, false, последнее упоминание.
## --help/--version as bool flags: =, clusters, false, last mention wins.

import std/options
import std/unittest
import results
import nimbra

proc runnable(name = "app"): Command =
  result = newCommand(name)
  result.setRun proc(args: seq[string]) = discard

suite "auto flags":
  test "true forms show help":
    let cmd = runnable()
    for argv in [@["--help"], @["-h"], @["--help=true"], @["-h=true"],
                 @["--help=1"], @["--help=yes"], @["--help=Y"]]:
      let parsed = cmd.parse(argv)
      check parsed.help
      check parsed.version == false

  test "false forms do not show help":
    var ran = false
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]) =
      ran = true
    for argv in [@["--help=false"], @["-h=false"], @["--help=0"],
                 @["--help=no"], @["--help=n"], @["--help="]]:
      ran = false
      let parsed = cmd.parse(argv)
      check parsed.help == false
      check cmd.tryExecute(argv).isOk
      check ran

  test "last mention wins":
    var ran = false
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]) =
      ran = true
    check cmd.parse(@["--help", "--help=false"]).help == false
    check cmd.tryExecute(@["--help", "--help=false"]).isOk
    check ran
    ran = false
    check cmd.parse(@["--help=false", "--help"]).help
    check cmd.tryExecute(@["--help=false", "--help"]).isOk
    check ran == false

    cmd.version = "1.2.3"
    check cmd.parse(@["--version", "--version=false"]).version == false
    check cmd.tryExecute(@["--version", "--version=false"]).isOk
    check ran
    ran = false
    check cmd.parse(@["--version=false", "--version"]).version
    check cmd.tryExecute(@["--version=false", "--version"]).isOk
    check ran == false

  test "invalid bool is a usage error":
    let cmd = runnable()
    for argv in [@["--help=maybe"], @["-h=maybe"], @["--help=maybe", "--help"]]:
      let bad = cmd.tryExecute(argv)
      check bad.error of ParsingFlagError
      let e = (ref ParsingFlagError)(bad.error)
      check e.flag == "help"
      check e.raw == "maybe"
      check e.isShort == false
      check exitCode(e) == 2
    cmd.version = "1.2.3"
    let ver = cmd.tryExecute(@["--version=maybe"])
    let ev = (ref ParsingFlagError)(ver.error)
    check ev.flag == "version"
    check ev.raw == "maybe"
    check exitCode(ev) == 2
    let leaf = newCommand("leaf")
    check leaf.tryExecute(@["--help=maybe"]).error of ParsingFlagError

  test "clusters":
    var verbose = false
    let cmd = runnable()
    cmd.version = "1.2.3"
    cmd.addFlag("verbose", verbose, short = some('v'))
    check cmd.parse(@["-vh"]).help
    check cmd.parse(@["-hv"]).help
    let justVersion = cmd.parse(@["-vV"])
    check justVersion.help == false
    check justVersion.version
    let both = cmd.parse(@["-Vh"])
    check both.help
    check both.version == false
    check cmd.parse(@["-hV"]).help
    verbose = false
    let off = cmd.parse(@["-vh=false"])
    check off.help == false
    check verbose
    check cmd.parse(@["-h=false"]).help == false

  test "flag values are not auto flags":
    var
      text = ""
      name = ""
    let cmd = runnable()
    cmd.addFlag("port", text, short = some('p'))
    cmd.addFlag("name", name)
    check cmd.parse(@["-p80h"]).help == false
    check text == "80h"
    var value = ""
    let taking = runnable()
    taking.addFlag("value", value, short = some('v'))
    check taking.parse(@["-vh"]).help == false
    check value == "h"
    check cmd.parse(@["--name", "--help"]).help == false
    check name == "--help"

  test "end of flags":
    let cmd = runnable()
    cmd.version = "1.2.3"
    let after = cmd.parse(@["--", "--help", "--version"])
    check after.help == false
    check after.version == false
    check after.args == @["--help", "--version"]

  test "user flags disable only their namespace":
    var
      help = false
      h = 0
      version = false
      ver = 0
    let longHelp = runnable()
    longHelp.addFlag("help", help)
    check longHelp.parse(@["--help=false"]).help == false
    check help == false
    check longHelp.parse(@["-h"]).help
    let shortHelp = runnable()
    shortHelp.addFlag("hh", h, short = some('h'))
    check shortHelp.parse(@["-h", "3"]).help == false
    check h == 3
    check shortHelp.parse(@["--help"]).help

    let longVer = runnable()
    longVer.version = "1.2.3"
    longVer.addFlag("version", version)
    check longVer.parse(@["--version=false"]).version == false
    check version == false
    check longVer.parse(@["-V"]).version
    let shortVer = runnable()
    shortVer.version = "1.2.3"
    shortVer.addFlag("rev", ver, short = some('V'))
    check shortVer.parse(@["-V", "2"]).version == false
    check ver == 2
    check shortVer.parse(@["--version"]).version

  test "version only on a versioned root":
    let
      root = runnable()
      sub = runnable("sub")
    root.add sub
    check root.tryExecute(@["--version"]).error of ParsingFlagError
    check root.tryExecute(@["sub", "--version"]).error of ParsingFlagError
    check root.tryExecute(@["sub", "-V"]).error of ParsingFlagError
    root.version = "1.2.3"
    check root.parse(@["--version"]).version
    check root.parse(@["-V"]).version
    check root.parse(@["--version=true"]).version
    check root.parse(@["-V=true"]).version
    check root.parse(@["--version=1"]).version
    check root.parse(@["--version=false"]).version == false
    check root.parse(@["-V=false"]).version == false
    check root.tryExecute(@["sub", "--version"]).error of ParsingFlagError

  test "help beats version and required":
    var n = 0
    let cmd = runnable()
    cmd.version = "1.2.3"
    cmd.addFlag("n", n, required = true)
    let both = cmd.parse(@["--help", "--version"])
    check both.help
    check both.version == false
    check cmd.parse(@["--help=false", "--version"]).version
    check cmd.parse(@["--help", "--version=false"]).help
    check cmd.tryExecute(@["--help=true"]).isOk
    check cmd.tryExecute(@["--help=false"]).error of MissingFlagError

  test "false help does not cancel unrunnable help":
    let leaf = newCommand("leaf")
    check leaf.parse(@["--help=false"]).help == false
    check leaf.parse(@["--help=false"]).wantsHelp
    check leaf.tryExecute(@["--help=false"]).isOk
    let parent = newCommand("p")
    parent.add newCommand("c")
    check parent.parse(@["--help=false", "x"]).wantsHelp == false
    check parent.tryExecute(@["--help=false", "x"]).error of UnknownCommandError

  test "command lookup stays on the command already chosen":
    let
      root = newCommand("app")
      serve = runnable("serve")
    root.version = "1.2.3"
    root.add serve
    let ahead = root.parse(@["--help", "serve"])
    check ahead.path.len == 1
    check ahead.help
    check root.parse(@["serve", "--help"]).path[^1].name == "serve"
    let passed = root.parse(@["--version=false", "serve"])
    check passed.path[^1].name == "serve"
    check passed.version == false
    check passed.help == false
