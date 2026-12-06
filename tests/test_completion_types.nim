import std/options
import std/unittest
import nimbra
import nimbra/commands/completion_types as shim_completion_types

type
  TestColor = enum
    tcRed = "red"
    tcGreen = "green"
    tcBlue = "blue"

  CustomObj = object
    x: int

  CustomExtType = distinct string

proc staticCompletionDirectives*(_: typedesc[CustomExtType]): CompletionDirectives =
  {cdFilterFileExt}

proc staticCompletionExts*(_: typedesc[CustomExtType]): seq[string] =
  @["nim", "nims"]

suite "completion_types":
  test "completion constructor":
    let c1 = completion("x", "d")
    check c1.value == "x"
    check c1.description == "d"

    let c2 = completion("only")
    check c2.value == "only"
    check c2.description == ""

  test "normalizeFileExts and completionResult overloads":
    let norm = normalizeFileExts([
      ".nim", "json", "", ".", "a/b", "a\\b", "a b", "a\tb", ".json", ".tar.gz"
    ])
    check norm == @["nim", "json", "tar.gz"]

    let r1 = completionResult(
      [completion("foo", "desc"), completion("bar")],
      directives = {cdFilterFileExt, cdKeepOrder},
      fileExts = [".nim", "", "bad/ext", "nims"],
    )
    check r1.items.len == 2
    check r1.items[0] == completion("foo", "desc")
    check r1.items[1] == completion("bar", "")
    check r1.directives == {cdFilterFileExt, cdKeepOrder}
    check r1.fileExts == @["nim", "nims"]
    check r1.diagnostic == ""

    let r2 = completionResult(
      ["alpha", "beta"],
      directives = {cdNoSpace},
    )
    check r2.items == @[completion("alpha"), completion("beta")]
    check r2.directives == {cdNoSpace}
    check r2.fileExts.len == 0
    check r2.diagnostic == ""

  test "validateDirectives detects conflicts without raising":
    var c1 = completionResult(
      ["a"],
      directives = {cdNoFileComp, cdFilterDirs},
    )
    check cdError in c1.directives
    check c1.diagnostic.len > 0

    var c2 = completionResult(
      ["a"],
      directives = {cdNoFileComp, cdFilterFiles},
    )
    check cdError in c2.directives
    check c2.diagnostic.len > 0

    var c3 = completionResult(
      ["a"],
      directives = {cdNoFileComp, cdFilterFileExt},
      fileExts = ["nim"],
    )
    check cdError in c3.directives
    check c3.diagnostic.len > 0

    var c4 = completionResult(
      ["a"],
      directives = {cdFilterDirs, cdFilterFiles},
    )
    check cdError in c4.directives
    check c4.diagnostic.len > 0

    var c5 = completionResult(
      ["a"],
      directives = {cdFilterFileExt},
      fileExts = ["", ".", "bad/ext"],
    )
    check c5.fileExts.len == 0
    check cdError in c5.directives
    check c5.diagnostic.len > 0

  test "staticCompletions for enum, Option, seq, and fallback":
    let expected = @[
      completion("red"),
      completion("green"),
      completion("blue"),
    ]
    check staticCompletions(TestColor) == expected
    check staticCompletions(Option[TestColor]) == expected
    check staticCompletions(seq[TestColor]) == expected

    # Regression check: newSeq[Completion]() instead of @[] inside when/compiles
    check staticCompletions(string).len == 0
    check staticCompletions(Option[string]).len == 0
    check staticCompletions(seq[string]).len == 0
    check staticCompletions(CustomObj).len == 0
    check staticCompletions(Option[CustomObj]).len == 0
    check staticCompletions(seq[CustomObj]).len == 0

  test "staticCompletionDirectives for built-in types and wrappers":
    check staticCompletionDirectives(TestColor) == {cdNoFileComp}
    check staticCompletionDirectives(string) == {cdNoFileComp}
    check staticCompletionDirectives(int) == {cdNoFileComp}
    check staticCompletionDirectives(uint) == {cdNoFileComp}
    check staticCompletionDirectives(float) == {cdNoFileComp}
    check staticCompletionDirectives(char) == {cdNoFileComp}
    check staticCompletionDirectives(bool) == {cdNoFileComp}
    check staticCompletionDirectives(Option[TestColor]) == {cdNoFileComp}
    check staticCompletionDirectives(seq[int]) == {cdNoFileComp}
    check staticCompletionDirectives(Option[CustomObj]) == {}
    check staticCompletionDirectives(seq[CustomObj]) == {}

  test "autoCompletions, autoDirectives, autoFileExts, and hasStaticCompletion":
    check autoCompletions(TestColor) == @[
      completion("red"),
      completion("green"),
      completion("blue"),
    ]
    check autoDirectives(TestColor) == {cdNoFileComp}
    check autoFileExts(TestColor).len == 0

    check autoCompletions(CustomObj).len == 0
    check autoDirectives(CustomObj) == {}
    check autoFileExts(CustomObj).len == 0

    check autoDirectives(CustomExtType) == {cdFilterFileExt}
    check autoFileExts(CustomExtType) == @["nim", "nims"]
    check autoFileExts(Option[CustomExtType]) == @["nim", "nims"]
    check autoFileExts(seq[CustomExtType]) == @["nim", "nims"]

    check hasStaticCompletion(TestColor)
    check hasStaticCompletion(string)
    check hasStaticCompletion(int)
    check hasStaticCompletion(bool)
    check hasStaticCompletion(Option[string])
    check hasStaticCompletion(seq[TestColor])
    check hasStaticCompletion(CustomExtType)
    check not hasStaticCompletion(CustomObj)
    check not hasStaticCompletion(Option[CustomObj])
    check not hasStaticCompletion(seq[CustomObj])

  test "CompletionContext and CompletionFunc":
    let ctx = CompletionContext(
      rootName: "app",
      path: @["remote", "add"],
      words: @["app", "remote", "add", "--tags", "ori"],
      args: @["ori"],
      current: "ori",
      flag: "tags",
      flagToken: "--tags",
      eqPrefix: "--tags=",
      afterDoubleDash: false,
    )
    check ctx.rootName == "app"
    check ctx.path == @["remote", "add"]
    check ctx.words.len == 5
    check ctx.args == @["ori"]
    check ctx.current == "ori"
    check ctx.flag == "tags"
    check ctx.flagToken == "--tags"
    check ctx.eqPrefix == "--tags="
    check not ctx.afterDoubleDash

    let fn: CompletionFunc = proc(c: CompletionContext): CompletionResult =
      completionResult([c.current & "gin"], directives = {cdNoFileComp})
    let res = fn(ctx)
    check res.items == @[completion("origin")]
    check res.directives == {cdNoFileComp}
    check shim_completion_types.cdNoFileComp == cdNoFileComp
