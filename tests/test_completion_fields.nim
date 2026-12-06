import std/options
import std/unittest
import nimbra
import nimbra/commands/flag
import nimbra/choices

type
  TestColor = enum
    tcRed = "red"
    tcGreen = "green"
    tcBlue = "blue"

suite "command and flag completion fields":
  test "setValidArgs with strings drops empties and duplicates":
    let c = newCommand("app")
    c.setValidArgs(["one", "two", "one", ""])
    check c.validArgs == @[completion("one"), completion("two")]
    check c.validArgsDirectives == {cdNoFileComp}
    check c.validArgsFileExts.len == 0
    check c.validArgsFunction.isNil

  test "setValidArgs with Completion keeps first duplicate and normalizes exts":
    let c = newCommand("app")
    c.setValidArgs(
      [
        Completion(value: "a", description: "A"),
        completion("b"),
        completion("a", "later"),
        completion(""),
      ],
      directives = {cdFilterFileExt},
      fileExts = [".nim", "nims", ""],
    )
    check c.validArgs == @[Completion(value: "a", description: "A"), completion("b")]
    check c.validArgsDirectives == {cdFilterFileExt}
    check c.validArgsFileExts == @["nim", "nims"]

  test "non-empty values that are all empty raise CliSettingError":
    let c = newCommand("app")
    expect CliSettingError:
      c.setValidArgs(["", ""])
    var none = newSeq[Completion]()
    none.add completion("")
    expect CliSettingError:
      c.setValidArgs(none)

  test "setValidArgs typedesc enum uses autoCompletions":
    let c = newCommand("app")
    c.setValidArgs(TestColor)
    check c.validArgs == @[completion("red"), completion("green"), completion("blue")]
    check c.validArgsDirectives == {cdNoFileComp}
    check c.validArgsFileExts.len == 0

  test "setValidArgs typedesc paths give directives without values":
    let c = newCommand("app")
    c.setValidArgs(DirPath)
    check c.validArgs.len == 0
    check c.validArgsDirectives == {cdFilterDirs}
    c.setValidArgs(FilePath)
    check c.validArgs.len == 0
    check c.validArgsDirectives == {cdFilterFiles}

  test "setValidArgsFunction clears the list and seq wrapper gets no file comp":
    let c = newCommand("app")
    c.setValidArgs(["x"], directives = {cdFilterFileExt}, fileExts = ["nim"])
    c.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        @[completion(ctx.current & "z")]
    )
    check c.validArgs.len == 0
    check not c.validArgsFunction.isNil
    check c.validArgsDirectives == {cdNoFileComp}
    check c.validArgsFileExts.len == 0
    let res = c.validArgsFunction(CompletionContext(current: "a"))
    check res.items == @[completion("az")]
    check res.directives == {cdNoFileComp}

  test "setValidArgs clears the function":
    let c = newCommand("app")
    c.setValidArgsFunction(proc(ctx: CompletionContext): seq[Completion] = @[])
    c.setValidArgs(["only"])
    check c.validArgs == @[completion("only")]
    check c.validArgsFunction.isNil

  test "clearValidArgs clears everything":
    let c = newCommand("app")
    c.setValidArgs(["x"], directives = {cdFilterFileExt}, fileExts = ["nim"])
    c.clearValidArgs()
    check c.validArgs.len == 0
    check c.validArgsFunction.isNil
    check c.validArgsDirectives == {}
    check c.validArgsFileExts.len == 0

  test "setFlagCompletion accepts name, long, short, and bare short":
    for spelling in ["env", "--env", "-e", "e"]:
      var env = ""
      let c = newCommand("app")
      c.addFlag("env", env, short = some('e'))
      c.setFlagCompletion(spelling, ["dev", "prod"])
      let idx = c.flagSet.findLong("env").get
      check c.flagSet[idx].valueCompletions == @[
        completion("dev"), completion("prod")
      ]

  test "setFlagCompletion resolves an alias to the canonical flag":
    var env = ""
    let c = newCommand("app")
    c.addFlag("env", env, aliases = @["environment"], short = some('e'))
    c.setFlagCompletion("--environment", ["dev"])
    let idx = c.flagSet.findLong("env").get
    check c.flagSet[idx].valueCompletions == @[completion("dev")]

  test "setFlagCompletion rejects an unknown flag":
    let c = newCommand("app")
    expect CliSettingError:
      c.setFlagCompletion("missing", ["x"])
    expect CliSettingError:
      c.setFlagCompletion("-z", ["x"])

  test "setFlagCompletion rejects a bool flag":
    var verbose = false
    let c = newCommand("app")
    c.addFlag("verbose", verbose, short = some('v'))
    expect CliSettingError:
      c.setFlagCompletion("verbose", ["true"])
    expect CliSettingError:
      c.setFlagCompletion("-v", ["true"])

  test "clearFlagCompletion on a bool flag is a harmless no-op":
    var verbose = false
    let c = newCommand("app")
    c.addFlag("verbose", verbose, short = some('v'))
    c.clearFlagCompletion("verbose") # must not raise

  test "setFlagCompletion normalizes exts and requires them with cdFilterFileExt":
    var env = ""
    let c = newCommand("app")
    c.addFlag("env", env)
    c.setFlagCompletion(
      "env", ["dev"], directives = {cdFilterFileExt}, fileExts = [".json", "yaml", ""]
    )
    let idx = c.flagSet.findLong("env").get
    check c.flagSet[idx].valueFileExts == @["json", "yaml"]
    check c.flagSet[idx].valueDirectives == {cdFilterFileExt}
    expect CliSettingError:
      c.setFlagCompletion("env", ["dev"], directives = {cdFilterFileExt})

  test "fileExts without cdFilterFileExt are ignored":
    var env = ""
    let c = newCommand("app")
    c.addFlag("env", env)
    c.setFlagCompletion("env", ["dev"], fileExts = ["json"])
    let idx = c.flagSet.findLong("env").get
    check c.flagSet[idx].valueFileExts.len == 0

  test "clearFlagCompletion clears list, function, directives, and exts":
    var env = ""
    let c = newCommand("app")
    c.addFlag("env", env)
    c.setFlagCompletion(
      "env", ["dev"], directives = {cdFilterFileExt}, fileExts = ["json"]
    )
    c.clearFlagCompletion("env")
    let idx = c.flagSet.findLong("env").get
    check c.flagSet[idx].valueCompletions.len == 0
    check c.flagSet[idx].valueCompletionFunction.isNil
    check c.flagSet[idx].valueDirectives == {}
    check c.flagSet[idx].valueFileExts.len == 0

  test "setFlagCompletion with a function clears the static list":
    var env = ""
    let c = newCommand("app")
    c.addFlag("env", env)
    c.setFlagCompletion("env", ["static"])
    c.setFlagCompletion(
      "env",
      proc(ctx: CompletionContext): seq[Completion] =
        @[completion(ctx.current)],
    )
    let idx = c.flagSet.findLong("env").get
    check c.flagSet[idx].valueCompletions.len == 0
    check not c.flagSet[idx].valueCompletionFunction.isNil
    check c.flagSet[idx].valueDirectives == {cdNoFileComp}
    let res = c.flagSet[idx].valueCompletionFunction(CompletionContext(current: "q"))
    check res.items == @[completion("q")]
    check res.directives == {cdNoFileComp}

  test "auto values from an enum appear on the Flag":
    var color = tcRed
    let c = newCommand("app")
    c.addFlag("color", color)
    let f = c.flagSet[0]
    check f.valueCompletions == @[
      completion("red"), completion("green"), completion("blue")
    ]
    check f.valueDirectives == {cdNoFileComp}
    check f.valueFileExts.len == 0

  test "auto values are not wrapped again for seq and Option":
    var colors: seq[TestColor] = @[]
    var maybe: Option[TestColor] = none(TestColor)
    let c = newCommand("app")
    c.addFlag("colors", colors)
    c.addFlag("maybe", maybe)
    let expected = @[completion("red"), completion("green"), completion("blue")]
    check c.flagSet[0].valueCompletions == expected
    check c.flagSet[1].valueCompletions == expected

  test "path flags get automatic directives":
    var dir: DirPath
    var file: FilePath
    let c = newCommand("app")
    c.addFlag("dir", dir)
    c.addFlag("file", file)
    check c.flagSet[0].valueDirectives == {cdFilterDirs}
    check c.flagSet[1].valueDirectives == {cdFilterFiles}
    check c.flagSet[0].valueCompletions.len == 0

  test "explicit registration overrides auto values and clear does not restore them":
    var color = tcRed
    let c = newCommand("app")
    c.addFlag("color", color)
    c.setFlagCompletion("color", ["custom"])
    let idx = c.flagSet.findLong("color").get
    check c.flagSet[idx].valueCompletions == @[completion("custom")]
    c.clearFlagCompletion("color")
    check c.flagSet[idx].valueCompletions.len == 0
    check c.flagSet[idx].valueDirectives == {}

  test "persistent completion registered on the root reaches an existing child":
    var env = ""
    let root = newCommand("app")
    root.addFlag("env", env, persistent = true)
    let child = newCommand("run")
    root.add child
    root.setFlagCompletion("env", ["dev", "prod"])
    let ci = child.flagSet.findLong("env").get
    check child.flagSet[ci].valueCompletions == @[completion("dev"), completion("prod")]
    root.clearFlagCompletion("env")
    check child.flagSet[ci].valueCompletions.len == 0

  test "persistent completion registered before add is copied to a new child":
    var env = ""
    let root = newCommand("app")
    root.addFlag("env", env, persistent = true)
    root.setFlagCompletion("env", ["dev"])
    let child = newCommand("run")
    root.add child
    let ci = child.flagSet.findLong("env").get
    check child.flagSet[ci].valueCompletions == @[completion("dev")]

  test "registering on a child does not touch the root or siblings":
    var env = ""
    let root = newCommand("app")
    root.addFlag("env", env, persistent = true)
    let child = newCommand("run")
    let sibling = newCommand("other")
    root.add child
    root.add sibling
    child.setFlagCompletion("env", ["only"])
    let ri = root.flagSet.findLong("env").get
    let si = sibling.flagSet.findLong("env").get
    let ci = child.flagSet.findLong("env").get
    check root.flagSet[ri].valueCompletions.len == 0
    check sibling.flagSet[si].valueCompletions.len == 0
    check child.flagSet[ci].valueCompletions == @[completion("only")]

  test "completion invoker runs before prepare and skips run":
    var ran = false
    var seenTokens: seq[string]
    var seenRoot: Command = nil
    let root = newCommand("app")
    root.setRun proc(args: seq[string]) = ran = true
    let old = completionInvoker
    defer:
      setCompletionInvoker(old)
    setCompletionInvoker(
      proc(r: Command, tokens: seq[string]): Option[int] =
        seenRoot = r
        seenTokens = tokens
        some(7)
    )
    let code = root.executeCode(@["serve", "--name=value"])
    check code == 7
    check seenRoot == root
    check seenTokens == @["serve", "--name=value"]
    check not ran

  test "completion invoker returning none lets normal execution continue":
    var ran = false
    let root = newCommand("app")
    root.setRun proc(args: seq[string]) = ran = true
    let old = completionInvoker
    defer:
      setCompletionInvoker(old)
    setCompletionInvoker(
      proc(r: Command, tokens: seq[string]): Option[int] = none(int)
    )
    let code = root.executeCode(@[])
    check code == 0
    check ran
  test "root.setFlagCompletion updates persistent copy but not an independent same-named child flag":
    # Persistent copy: root owns the flag, child received a copy.
    # Persistent-копия: флаг принадлежит корню, ребёнок получил копию.
    var rootEnv = ""
    let root = newCommand("app")
    root.addFlag("env", rootEnv, persistent = true)
    let ownChild = newCommand("run")
    root.add ownChild

    root.setFlagCompletion("env", ["dev", "prod"])

    let rootIdx = root.flagSet.findLong("env").get
    let ownIdx = ownChild.flagSet.findLong("env").get
    check root.flagSet[rootIdx].valueCompletions == @[
      completion("dev"), completion("prod")
    ]
    check ownChild.flagSet[ownIdx].valueCompletions == @[
      completion("dev"), completion("prod")
    ]

    # Independent same-named flag: different owner, must stay untouched.
    # Независимый одноимённый флаг: другой владелец, менять нельзя.
    var r2Env = ""
    let root2 = newCommand("app2")
    root2.addFlag("env", r2Env)
    var cEnv = ""
    let child2 = newCommand("run2")
    child2.addFlag("env", cEnv)
    root2.add child2
    root2.setFlagCompletion("env", ["dev"])
    let r2Idx = root2.flagSet.findLong("env").get
    let c2Idx = child2.flagSet.findLong("env").get
    check root2.flagSet[r2Idx].valueCompletions == @[completion("dev")]
    check child2.flagSet[c2Idx].valueCompletions.len == 0

  test "setValidArgs rejects invalid Literal lists at compile time":
    type BadLit = Literal[@["a", "a"]]
    let c = newCommand("app")
    check not compiles(c.setValidArgs(BadLit))
    check not compiles(c.setValidArgs(Option[BadLit]))
    check not compiles(c.setValidArgs(seq[BadLit]))
