## Явно переданные флаги: absent, default и explicit false.
## Flags that were actually present: absent, default, and explicit false.

import std/options
import std/unittest
import nimbra

suite "changed":
  test "absent with a default is not changed":
    var name = ""
    let cmd = newCommand("app")
    cmd.addFlag("name", name, default = some("d"))
    let parsed = cmd.parse(@[])
    check parsed.changed("name") == false
    check name == "d"
    check parsed.changedNames().len == 0

  test "absent without a default is not changed":
    var name = "keep"
    let cmd = newCommand("app")
    cmd.addFlag("name", name)
    check cmd.parse(@[]).changed("name") == false
    check name == "keep"

  test "scalar value is changed":
    var name = ""
    let cmd = newCommand("app")
    cmd.addFlag("name", name)
    let spaced = cmd.parse(@["--name", "ann"])
    check spaced.changed("name")
    check name == "ann"
    let eq = cmd.parse(@["--name=bob"])
    check eq.changed("name")
    check name == "bob"

  test "bool without a value is changed":
    var verbose = false
    let cmd = newCommand("app")
    cmd.addFlag("verbose", verbose)
    check cmd.parse(@["--verbose"]).changed("verbose")
    check verbose

  test "explicit false is changed":
    var verbose = true
    let cmd = newCommand("app")
    cmd.addFlag("verbose", verbose)
    let parsed = cmd.parse(@["--verbose=false"])
    check parsed.changed("verbose")
    check verbose == false
    check cmd.parse(@["--verbose=0"]).changed("verbose")
    check cmd.parse(@["--verbose=no"]).changed("verbose")
    check cmd.parse(@["--verbose=off"]).changed("verbose")

  test "alias resolves to the canonical name":
    var name = ""
    let cmd = newCommand("app")
    cmd.addFlag("name", name, aliases = @["who"])
    let parsed = cmd.parse(@["--who", "ann"])
    check parsed.changed("name")
    check parsed.changed("who")
    check parsed.changedNames() == @["name"]

  test "seq is changed after one mention and stays changed":
    var tags: seq[string]
    let cmd = newCommand("app")
    cmd.addFlag("tag", tags)
    check cmd.parse(@["--tag", "a"]).changed("tag")
    let twice = cmd.parse(@["--tag", "a", "--tag", "b"])
    check twice.changed("tag")
    check tags == @["a", "b"]
    check twice.changedNames() == @["tag"]

  test "persistent flag is changed on the selected command":
    var
      config = ""
      verbose = false
    let root = newCommand("app")
    root.addFlag("config", config, persistent = true)
    let child = newCommand("child")
    child.addFlag("verbose", verbose)
    child.setRun proc(args: seq[string]) = discard
    root.add child
    let before = root.parse(@["--config", "a.toml", "child"])
    check before.changed("config")
    check before.changed("verbose") == false
    check config == "a.toml"
    let after = root.parse(@["child", "--config=b.toml", "--verbose"])
    check after.changed("config")
    check after.changed("verbose")
    check after.changedNames() == @["verbose", "config"]

  test "unknown name raises CliSettingError":
    let cmd = newCommand("app")
    let parsed = cmd.parse(@[])
    expect CliSettingError:
      discard parsed.changed("missing")
    expect CliSettingError:
      discard parsed.changed("help")

  test "changedNames follows registration order":
    var
      first = ""
      second = 0
      third = false
    let cmd = newCommand("app")
    cmd.addFlag("first", first)
    cmd.addFlag("second", second)
    cmd.addFlag("third", third)
    let parsed = cmd.parse(@["--third", "--first", "a", "--second", "2"])
    check parsed.changedNames() == @["first", "second", "third"]

  test "a later parse does not keep the previous marks":
    var name = ""
    let cmd = newCommand("app")
    cmd.addFlag("name", name, default = some("d"))
    check cmd.parse(@["--name", "a"]).changed("name")
    check name == "a"
    let again = cmd.parse(@[])
    check again.changed("name") == false
    check name == "d"

  test "help short-circuits changed marks":
    var verbose = false
    let cmd = newCommand("app")
    cmd.addFlag("verbose", verbose)
    let parsed = cmd.parse(@["--verbose", "--help"])
    check parsed.help
    check parsed.changed("verbose") == false
    check parsed.changedNames().len == 0
    expect CliSettingError:
      discard parsed.changed("help")

  test "version short-circuits changed marks":
    var verbose = false
    let cmd = newCommand("app")
    cmd.version = "1.0.0"
    cmd.addFlag("verbose", verbose)
    let parsed = cmd.parse(@["--verbose", "--version"])
    check parsed.version
    check parsed.changed("verbose") == false
    check parsed.changedNames().len == 0
    expect CliSettingError:
      discard parsed.changed("version")

  test "changedNames ignores automatic help and version":
    var name = ""
    let cmd = newCommand("app")
    cmd.version = "1.0.0"
    cmd.addFlag("name", name)
    let parsed = cmd.parse(@["--name", "a"])
    check parsed.changedNames() == @["name"]

  test "a failed parse does not leak changed state":
    var
      name = "old"
      need = 0
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]) = discard
    cmd.addFlag("name", name)
    cmd.addFlag("need", need, required = true)
    expect MissingFlagError:
      discard cmd.parse(@["--name", "temp"])
    let again = cmd.parse(@["--need", "4"])
    check again.changed("name") == false
    check again.changed("need")
    check again.changedNames() == @["need"]
