## Ядро `__complete`: разбор контекста, источники значений и протокол.
## Core of `__complete`: context parsing, value sources, and protocol output.

import std/options
import std/os
import std/strutils
import std/unittest
import ../src/stdconv
import ../src/pathutils
import ../src/commands/command
import ../src/commands/flag
import ../src/commands/completion_types
import ../src/commands/completion_protocol

proc sampleTree(): Command =
  var
    config = ""
    verbose = false
    env = ""
    port = 0
  result = newCommand("app")
  result.version = "1.2.3"
  result.addFlag(
    "config", config, short = some('c'), persistent = true, help = "config file"
  )
  result.addFlag(
    "verbose", verbose, short = some('v'), aliases = @["talk"], help = "verbose output"
  )
  let serve = newCommand(
    "serve", help = "start the server\nlong description", aliases = @["s"]
  )
  serve.addFlag("env", env, short = some('e'), help = "deployment environment")
  serve.addFlag("port", port, short = some('p'), help = "port to listen on")
  serve.setFlagCompletion("env", ["dev", "prod"])
  result.add serve

proc hasValue(r: CompletionResult, value: string): bool =
  for item in r.items:
    if item.value == value:
      return true

proc descriptionOf(r: CompletionResult, value: string): string =
  for item in r.items:
    if item.value == value:
      return item.description

proc valueList(r: CompletionResult): seq[string] =
  for item in r.items:
    result.add item.value

var tempCounter = 0

proc tempPath(tag: string): string =
  inc tempCounter
  getTempDir() / ("nimbra-cp-" & tag & "-" & $getCurrentProcessId() & "-" &
    $tempCounter & ".txt")

proc render(r: CompletionResult): string =
  let path = tempPath("out")
  let f = open(path, fmWrite)
  writeCompletion(r, f)
  f.close()
  result = readFile(path)
  removeFile(path)

proc runCaptured(root: Command, words: seq[string]): tuple[stdoutText, stderrText: string, code: int] =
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

suite "completion protocol: subcommands and flags":
  test "subcommands and aliases use the first line of help":
    let root = sampleTree()
    let r = completeForContext(root, @[""])
    check r.items.contains(completion("serve", "start the server"))
    check r.items.contains(completion("s", "start the server"))
    check cdNoFileComp in r.directives

  test "empty words mean one empty current word":
    let root = sampleTree()
    let empty = completeForContext(root, @[])
    let blank = completeForContext(root, @[""])
    check valueList(empty) == valueList(blank)
    check empty.directives == blank.directives

  test "flag names, aliases, shorts and automatic flags":
    let root = sampleTree()
    let r = completeForContext(root, @["--"])
    for token in [
      "--config", "-c", "--verbose", "--talk", "-v", "--help", "-h", "--version", "-V"
    ]:
      check hasValue(r, token)
    check not hasValue(r, "--config=")
    check not hasValue(r, "--verbose=")
    check cdNoFileComp in r.directives

  test "persistent flags are visible on descendants":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "--"])
    check hasValue(r, "--config")
    check hasValue(r, "-c")
    check hasValue(r, "--env")
    check hasValue(r, "-e")

  test "a user help flag is not duplicated and a user version flag wins":
    var help = false
    var version = false
    let root = newCommand("app")
    root.version = "1"
    root.addFlag("help", help, short = some('h'), help = "custom help")
    root.addFlag("version", version, help = "custom version")
    let r = completeForContext(root, @["--"])
    var helpCount = 0
    var versionCount = 0
    for item in r.items:
      if item.value == "--help":
        inc helpCount
      if item.value == "-h":
        check item.description == "custom help"
      if item.value == "--version":
        inc versionCount
    check helpCount == 1
    check versionCount == 1
    check descriptionOf(r, "--version") == "custom version"

  test "version flags appear only when the root has a version":
    let root = newCommand("app")
    let noVersion = completeForContext(root, @["--"])
    check not hasValue(noVersion, "--version")
    check not hasValue(noVersion, "-V")
    root.version = "1"
    let withVersion = completeForContext(root, @["--"])
    check hasValue(withVersion, "--version")
    check hasValue(withVersion, "-V")

  test "hidden and deprecated flags are not offered":
    var secret = false
    var old = false
    let root = newCommand("app")
    root.addFlag("secret", secret, hidden = true)
    root.addFlag("old", old, deprecated = "use --new")
    let r = completeForContext(root, @["--"])
    check not hasValue(r, "--secret")
    check not hasValue(r, "--old")
    check hasValue(r, "--help")

suite "completion protocol: flag values":
  test "a current flag name is not a value":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "--env"])
    check hasValue(r, "--env")
    check hasValue(r, "-e")
    check not hasValue(r, "dev")
    check not hasValue(r, "prod")

  test "a previous flag takes the current word as a value":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "--env", ""])
    check valueList(r) == @["dev", "prod"]
    check cdNoFileComp in r.directives

  test "a previous short flag takes the current word as a value":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "-e", "de"])
    check valueList(r) == @["dev", "prod"]

  test "a short flag as the current word is a name":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "-p"])
    check hasValue(r, "-p")
    check hasValue(r, "--port")
    check not hasValue(r, "80")

  test "a long equal form adds the prefix to every value":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "--env=de"])
    check valueList(r) == @["--env=dev", "--env=prod"]
    check cdNoFileComp in r.directives

  test "a short equal form adds its own prefix":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "-e=de"])
    check valueList(r) == @["-e=dev", "-e=prod"]

  test "a glued short value is a flag token, not a value":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "-ede"])
    check hasValue(r, "--env")
    check not hasValue(r, "dev")

  test "bool --verbose= proposes full tokens":
    let root = sampleTree()
    let r = completeForContext(root, @["--verbose="])
    check valueList(r) == @["--verbose=true", "--verbose=false"]
    check cdNoFileComp in r.directives

  test "a hidden flag still resolves its value":
    var ghost = ""
    let root = newCommand("app")
    root.addFlag("ghost", ghost, hidden = true)
    root.setFlagCompletion("ghost", ["boo"])
    let r = completeForContext(root, @["--ghost", ""])
    check valueList(r) == @["boo"]
    check not hasValue(completeForContext(root, @["--"]), "--ghost")

  test "a deprecated flag still resolves its value":
    var legacy = ""
    let root = newCommand("app")
    root.addFlag("legacy", legacy, deprecated = "use --new")
    root.setFlagCompletion("legacy", ["old"])
    let r = completeForContext(root, @["--legacy", ""])
    check valueList(r) == @["old"]

  test "a value callback sees flag, flagToken and the value current":
    let root = sampleTree()
    var seen: CompletionContext
    let serve = root.subcommands[0]
    serve.setFlagCompletion(
      "env",
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[completion("callback")],
    )
    let r = completeForContext(root, @["serve", "--env", "de"])
    check valueList(r) == @["callback"]
    check seen.rootName == "app"
    check seen.path == @["serve"]
    check seen.words == @["serve", "--env", "de"]
    check seen.args.len == 0
    check seen.current == "de"
    check seen.flag == "env"
    check seen.flagToken == "--env"
    check seen.eqPrefix == ""
    check not seen.afterDoubleDash

  test "a value callback sees the equal-form fields":
    let root = sampleTree()
    var seen: CompletionContext
    let serve = root.subcommands[0]
    serve.setFlagCompletion(
      "env",
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[completion("callback")],
    )
    let r = completeForContext(root, @["serve", "--env=de"])
    check valueList(r) == @["--env=callback"]
    check seen.current == "de"
    check seen.flag == "env"
    check seen.flagToken == "--env"
    check seen.eqPrefix == "--env="

  test "a short equal form keeps the typed token":
    let root = sampleTree()
    var seen: CompletionContext
    let serve = root.subcommands[0]
    serve.setFlagCompletion(
      "env",
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[completion("callback")],
    )
    let r = completeForContext(root, @["serve", "-e=de"])
    check valueList(r) == @["-e=callback"]
    check seen.flag == "env"
    check seen.flagToken == "-e"
    check seen.eqPrefix == "-e="

suite "completion protocol: positionals":
  test "validArgs are not filtered by the current prefix":
    let root = newCommand("app")
    root.setValidArgs(["alpha", "beta"])
    let r = completeForContext(root, @["a"])
    check valueList(r) == @["alpha", "beta"]
    check cdNoFileComp in r.directives

  test "validArgs are added after a positional":
    let root = newCommand("app")
    root.setValidArgs(["alpha", "beta"])
    let r = completeForContext(root, @["other", ""])
    check valueList(r) == @["alpha", "beta"]

  test "subcommands and validArgs can be offered together":
    let root = newCommand("app")
    root.setValidArgs(["value"])
    root.add newCommand("run", help = "run it")
    let r = completeForContext(root, @[""])
    check hasValue(r, "run")
    check hasValue(r, "value")
    check cdNoFileComp in r.directives

  test "a positional callback sees path, args, current and afterDoubleDash":
    let root = sampleTree()
    var seen: CompletionContext
    let serve = root.subcommands[0]
    serve.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[completion("a"), completion("b")],
    )
    let r = completeForContext(root, @["s", "--", "one", "tw"])
    check valueList(r) == @["a", "b"]
    check seen.path == @["serve"]
    check seen.args == @["one"]
    check seen.current == "tw"
    check seen.flag == ""
    check seen.flagToken == ""
    check seen.eqPrefix == ""
    check seen.afterDoubleDash
    check cdNoFileComp in r.directives

  test "a positional callback sees positionals before the current word":
    let root = sampleTree()
    var seen: CompletionContext
    let serve = root.subcommands[0]
    serve.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    discard completeForContext(root, @["serve", "first", "second", ""])
    check seen.args == @["first", "second"]
    check seen.current == ""

  test "a child path resolves through an alias":
    let root = sampleTree()
    var seen: CompletionContext
    let serve = root.subcommands[0]
    serve.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    discard completeForContext(root, @["s", ""])
    check seen.path == @["serve"]

  test "hidden and deprecated commands are not offered but resolve by name":
    let hidden = newCommand("secret", help = "hidden", hidden = true)
    hidden.setValidArgs(["inside"])
    let old = newCommand("retired", help = "old", deprecated = "use new")
    old.setValidArgs(["legacy"])
    let root = newCommand("app")
    root.add hidden
    root.add old
    let offered = completeForContext(root, @[""])
    check not hasValue(offered, "secret")
    check not hasValue(offered, "retired")
    check valueList(completeForContext(root, @["secret", ""])) == @["inside"]
    check valueList(completeForContext(root, @["retired", ""])) == @["legacy"]

  test "required flags and run handlers do not run during completion":
    var ran = 0
    var preRan = 0
    var postRan = 0
    var token = ""
    let child = newCommand("serve")
    child.addFlag("token", token, required = true)
    child.setRun proc(args: seq[string]) = inc ran
    child.setPreRun proc(args: seq[string]) = inc preRan
    child.setPostRun proc(args: seq[string]) = inc postRan
    child.setValidArgs(["ok"])
    let root = newCommand("app")
    root.add child
    let r = completeForContext(root, @["serve", ""])
    check valueList(r) == @["ok"]
    check ran == 0
    check preRan == 0
    check postRan == 0

suite "completion protocol: double dash and parsing":
  test "double dash before the current word disables flags and children":
    let root = sampleTree()
    let r = completeForContext(root, @["--", ""])
    check not hasValue(r, "--env")
    check not hasValue(r, "serve")
    check not hasValue(r, "s")
    check r.items.len == 0
    check r.directives == {}

  test "double dash as the current word is a long flag prefix":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "--"])
    check hasValue(r, "--env")
    check hasValue(r, "--port")
    check not hasValue(r, "dev")

  test "double dash as the current word wins over a pending value flag":
    let root = sampleTree()
    let r = completeForContext(root, @["serve", "--env", "--"])
    check hasValue(r, "--env")
    check not hasValue(r, "dev")

  test "double dash as the current word after a previous double dash is positional":
    let root = newCommand("app")
    var seen: CompletionContext
    root.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    let r = completeForContext(root, @["--", "--"])
    check r.items.len == 0
    check seen.afterDoubleDash
    check seen.current == "--"

  test "an unknown flag does not consume the next word, so a child still resolves":
    let root = sampleTree()
    var seen: CompletionContext
    let serve = root.subcommands[0]
    serve.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    discard completeForContext(root, @["--bogus", "serve", ""])
    check seen.path == @["serve"]
    check seen.args.len == 0

  test "an unknown flag in the current word still offers known flags":
    let root = sampleTree()
    let r = completeForContext(root, @["--bogus"])
    check hasValue(r, "--env") or hasValue(r, "--config")

  test "negative numbers are positionals without a digit short flag":
    let root = newCommand("app")
    var seen: CompletionContext
    root.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    discard completeForContext(root, @["-4"])
    check seen.current == "-4"
    check seen.args.len == 0
    discard completeForContext(root, @["-1.5"])
    check seen.current == "-1.5"
    check seen.args.len == 0

  test "a digit short flag wins over a negative number":
    var four = false
    let root = newCommand("app")
    root.addFlag("four", four, short = some('4'))
    let r = completeForContext(root, @["-4"])
    check hasValue(r, "--four")
    check hasValue(r, "-4")

  test "a bool short cluster does not consume the next word":
    var a = false
    var b = false
    let root = newCommand("app")
    root.addFlag("alpha", a, short = some('a'))
    root.addFlag("beta", b, short = some('b'))
    root.add newCommand("serve")
    let r = completeForContext(root, @["-ab", "serve", ""])
    check r.items.len == 0
    # serve resolved, so its (empty) positional set is used.
    check not hasValue(r, "serve")

  test "a value-taking flag inside a cluster takes the remainder":
    var a = ""
    var b = false
    let root = newCommand("app")
    root.addFlag("alpha", a, short = some('a'))
    root.addFlag("beta", b, short = some('b'))
    let serve = newCommand("serve")
    var seen: CompletionContext
    serve.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    root.add serve
    discard completeForContext(root, @["serve", "-ab", "value", ""])
    check seen.path == @["serve"]
    check seen.args == @["value"]

  test "attached short values in previous words are one token":
    let root = sampleTree()
    var seen: CompletionContext
    let serve = root.subcommands[0]
    serve.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    discard completeForContext(root, @["serve", "-p80", ""])
    check seen.args.len == 0
    discard completeForContext(root, @["serve", "-p=80", ""])
    check seen.args.len == 0
    discard completeForContext(root, @["serve", "-p", "80", ""])
    check seen.args.len == 0

  test "a flag value may be attached or separate in previous words":
    let root = sampleTree()
    var seen: CompletionContext
    let serve = root.subcommands[0]
    serve.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    discard completeForContext(root, @["serve", "--env=dev", ""])
    check seen.args.len == 0
    discard completeForContext(root, @["serve", "--env", "dev", ""])
    check seen.args.len == 0

  test "after the first non-command positional, later child names are args":
    let root = sampleTree()
    var seen: CompletionContext
    root.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    discard completeForContext(root, @["other", "serve", ""])
    check seen.path.len == 0
    check seen.args == @["other", "serve"]

  test "flags are still parsed after a blocking positional":
    let root = newCommand("app")
    root.add newCommand("serve")
    let other = newCommand("other")
    var seen: CompletionContext
    other.setValidArgsFunction(
      proc(ctx: CompletionContext): seq[Completion] =
        seen = ctx
        @[],
    )
    root.add other
    discard completeForContext(root, @["other", "--bogus", ""])
    check seen.path == @["other"]
    check seen.args.len == 0

suite "completion protocol: directives and context":
  test "static flag values carry directives and extensions":
    let root = sampleTree()
    let serve = root.subcommands[0]
    serve.setFlagCompletion(
      "env", ["rs", "ts"], directives = {cdFilterFileExt}, fileExts = ["rs", "ts"]
    )
    let r = completeForContext(root, @["serve", "--env="])
    check valueList(r) == @["--env=rs", "--env=ts"]
    check cdFilterFileExt in r.directives
    check r.fileExts == @["rs", "ts"]
    let lines = render(r).splitLines()
    check lines[0] == "--env=rs"
    check lines[1] == "--env=ts"
    check lines[2] == ":ext=rs,ts"

  test "static positional values carry directives and extensions":
    let root = newCommand("app")
    root.setValidArgs(
      ["a", "b"], directives = {cdFilterFileExt}, fileExts = ["rs", "ts"]
    )
    let r = completeForContext(root, @[""])
    check valueList(r) == @["a", "b"]
    check cdFilterFileExt in r.directives
    check r.fileExts == @["rs", "ts"]
    check render(r) == "a\nb\n:ext=rs,ts\n"

  test "conflicting directives become cdError with a diagnostic":
    let root = sampleTree()
    let serve = root.subcommands[0]
    serve.setFlagCompletion(
      "env",
      proc(ctx: CompletionContext): CompletionResult =
        completionResult(["x"], directives = {cdNoFileComp, cdFilterDirs}),
    )
    let r = completeForContext(root, @["serve", "--env", ""])
    check cdError in r.directives
    check r.diagnostic.len > 0
    check render(r) == ":error\n"

  test "ext without extensions becomes cdError with a diagnostic":
    let root = sampleTree()
    let serve = root.subcommands[0]
    serve.setFlagCompletion(
      "env",
      proc(ctx: CompletionContext): CompletionResult =
        CompletionResult(directives: {cdFilterFileExt}),
    )
    let r = completeForContext(root, @["serve", "--env", ""])
    check cdError in r.directives
    check r.diagnostic.len > 0

  test "fileExts are normalized and kept only with cdFilterFileExt":
    let root = sampleTree()
    let serve = root.subcommands[0]
    serve.setFlagCompletion(
      "env",
      proc(ctx: CompletionContext): CompletionResult =
        CompletionResult(
          items: @[completion("x")],
          directives: {cdFilterFileExt},
          fileExts: @[".rs", "ts", "", ".ts"],
        ),
    )
    let r = completeForContext(root, @["serve", "--env", ""])
    check r.fileExts == @["rs", "ts"]
    let noExt = CompletionResult(
      items: @[completion("x")], directives: {cdNoFileComp}, fileExts: @["rs"]
    )
    check render(noExt) == "x\n:nofile\n"

  test "directive tokens have a stable order":
    let r = CompletionResult(
      directives: {cdNoSpace, cdNoFileComp, cdKeepOrder},
      items: @[completion("x")],
    )
    check render(r) == "x\n:nofile,nospace,keeporder\n"
    let dirs = CompletionResult(directives: {cdFilterDirs})
    check render(dirs) == ":dirs\n"
    let files = CompletionResult(directives: {cdFilterFiles})
    check render(files) == ":files\n"

  test "a value callback error becomes :error with a diagnostic":
    let root = sampleTree()
    let serve = root.subcommands[0]
    serve.setFlagCompletion(
      "env",
      proc(ctx: CompletionContext): CompletionResult =
        raise newException(ValueError, "boom"),
    )
    let r = completeForContext(root, @["serve", "--env", ""])
    check r.items.len == 0
    check r.directives == {cdError}
    check "boom" in r.diagnostic

  test "a positional callback error becomes :error with a diagnostic":
    let root = newCommand("app")
    root.setValidArgsFunction(
      proc(ctx: CompletionContext): CompletionResult =
        raise newException(ValueError, "positional boom"),
    )
    let r = completeForContext(root, @[""])
    check r.items.len == 0
    check r.directives == {cdError}
    check "positional boom" in r.diagnostic

  test "runComplete writes :error to stdout and the diagnostic to stderr":
    let root = newCommand("app")
    root.setValidArgsFunction(
      proc(ctx: CompletionContext): CompletionResult =
        raise newException(ValueError, "boom"),
    )
    let captured = runCaptured(root, @[""])
    check captured.code == 0
    check captured.stdoutText == ":error\n"
    check "boom" in captured.stderrText

  test "runComplete falls back to a generic diagnostic":
    let root = newCommand("app")
    root.setValidArgsFunction(
      proc(ctx: CompletionContext): CompletionResult =
        raise newException(ValueError, ""),
    )
    let captured = runCaptured(root, @[""])
    check captured.code == 0
    check captured.stdoutText == ":error\n"
    check captured.stderrText == "completion callback failed\n"

suite "completion protocol: protocol output":
  test "values with tabs or newlines are dropped":
    let r = CompletionResult(
      items: @[
        completion("good", "fine"),
        completion("bad\tvalue", "x"),
        completion("bad\nvalue", "x"),
        completion("bad\rvalue", "x"),
        completion("", "empty"),
      ]
    )
    check render(r) == "good\tfine\n:\n"

  test "descriptions with tabs or newlines become spaces":
    let r = CompletionResult(
      items: @[
        completion("one", "first\tline"),
        completion("two", "a\nb"),
        completion("three", "c\rd"),
      ]
    )
    check render(r) == "one\tfirst line\ntwo\ta b\nthree\tc d\n:\n"

  test "duplicates collapse by value and the first description wins":
    let r = CompletionResult(
      items: @[
        completion("one", "first"),
        completion("one", "second"),
        completion("two"),
      ]
    )
    check render(r) == "one\tfirst\ntwo\n:\n"

  test "the last line is printed for an empty list":
    check render(CompletionResult()) == ":\n"

  test "the last line is printed when every value is dropped":
    let r = CompletionResult(items: @[completion("bad\tvalue"), completion("")])
    check render(r) == ":\n"

suite "completion protocol: virtual completion":
  test "the virtual command offers shells":
    let root = newCommand("app")
    let r = completeForContext(root, @["completion", ""])
    check valueList(r) == @["bash", "zsh", "fish", "pwsh", "nu"]
    check cdNoFileComp in r.directives

  test "the virtual command does not filter by prefix":
    let root = newCommand("app")
    let r = completeForContext(root, @["completion", "b"])
    check valueList(r) == @["bash", "zsh", "fish", "pwsh", "nu"]

  test "the virtual command offers help flags on double dash":
    let root = newCommand("app")
    let r = completeForContext(root, @["completion", "--"])
    check valueList(r) == @["--help", "-h"]
    check cdNoFileComp in r.directives

  test "the virtual command offers nothing after a shell name":
    let root = newCommand("app")
    let r = completeForContext(root, @["completion", "bash", ""])
    check r.items.len == 0
    check cdNoFileComp in r.directives

  test "a user command named completion disables the virtual one":
    let root = newCommand("app")
    let completionCmd = newCommand("completion", help = "mine")
    completionCmd.setValidArgs(["custom"])
    root.add completionCmd
    let r = completeForContext(root, @["completion", ""])
    check valueList(r) == @["custom"]
    check "bash" notin valueList(r)

  test "a user alias named completion disables the virtual one":
    let root = newCommand("app")
    let generate = newCommand("generate", aliases = @["completion"])
    generate.setValidArgs(["own"])
    root.add generate
    let r = completeForContext(root, @["completion", ""])
    check valueList(r) == @["own"]

  test "a hidden user command named completion still wins":
    let root = newCommand("app")
    let completionCmd = newCommand("completion", hidden = true)
    completionCmd.setValidArgs(["hidden-own"])
    root.add completionCmd
    let r = completeForContext(root, @["completion", ""])
    check valueList(r) == @["hidden-own"]
suite "completion protocol: children mixed with file/dir args":
  test "visible child plus DirPath keeps filter, child, and no error":
    let root = newCommand("app")
    let run = newCommand("run", help = "run task")
    root.add run
    root.setValidArgs(DirPath)
    let r = completeForContext(root, @[""])
    check hasValue(r, "run")
    check cdFilterDirs in r.directives
    check cdNoFileComp notin r.directives
    check cdError notin r.directives
    check r.diagnostic.len == 0

  test "visible child plus FilePath keeps filter, child, and no error":
    let root = newCommand("app")
    let run = newCommand("run", help = "run task")
    root.add run
    root.setValidArgs(FilePath)
    let r = completeForContext(root, @[""])
    check hasValue(r, "run")
    check cdFilterFiles in r.directives
    check cdNoFileComp notin r.directives
    check cdError notin r.directives
    check r.diagnostic.len == 0

  test "visible child plus file-ext filter keeps filter, child, and no error":
    let root = newCommand("app")
    let run = newCommand("run", help = "run task")
    root.add run
    root.setValidArgs(["x"], directives = {cdFilterFileExt}, fileExts = ["rs"])
    let r = completeForContext(root, @[""])
    check hasValue(r, "run")
    check hasValue(r, "x")
    check cdFilterFileExt in r.directives
    check r.fileExts == @["rs"]
    check cdNoFileComp notin r.directives
    check cdError notin r.directives
    check r.diagnostic.len == 0

  test "positional callback diagnostic is preserved":
    let root = newCommand("app")
    root.setValidArgsFunction(
      proc(ctx: CompletionContext): CompletionResult =
        CompletionResult(
          items: @[],
          directives: {cdError},
          fileExts: @[],
          diagnostic: "repository unavailable",
        )
    )
    let r = completeForContext(root, @[""])
    check r.items.len == 0
    check r.directives == {cdError}
    check r.diagnostic == "repository unavailable"

  test "virtual completion does not descend into a real child named bash":
    let root = newCommand("app")
    let bash = newCommand("bash", help = "real bash command")
    root.add bash
    let top = completeForContext(root, @["completion", ""])
    check valueList(top) == @["bash", "zsh", "fish", "pwsh", "nu"]
    let nested = completeForContext(root, @["completion", "bash", ""])
    check nested.items.len == 0
    check nested.directives == {cdNoFileComp}
