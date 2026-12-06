## Литералы и выбор из enum.
## Literals and enum choices.

import std/options
import std/unittest
import nimbra
import nimbra/choices as shim_choices

type
  OutputFormat = enum
    ofJson = "json"
    ofYaml = "yaml"
    ofToml = "toml"

  PlainFormat = enum
    pfJson
    pfYaml

  Level = enum
    lvDebug = "debug"
    lvInfo = "info"
    lvWarn = "warn"

  Pretty = enum
    JsonPretty
    HTTPServer

  CollisionSnake = enum
    csJsonDataOne = "JSONData"
    csJsonDataTwo = "jsonData"

  CollisionLower = enum
    clFooBarOne = "FooBar"
    clFooBarTwo = "fooBar"

const envs = @["dev", "stage", "prod"]
type Env = Literal[envs]

type DirectEnv = Literal[@["plain", "rich"]]

type LevelArg = Choice[Level, nsAsIs]
type PrettyCamel = Choice[Pretty, nsCamelCase]

literalType MyEnv, @["alpha", "beta"]

const formats = intoLiteral(OutputFormat, nsKebabCase)
type Format = Literal[formats]
literalType Format2, intoLiteral(OutputFormat, nsKebabCase)

template badLiteral(name: untyped, values: untyped): untyped =
  literalType name, values

suite "choices":
  test "nimbra/choices re-exports the module":
    check shim_choices.nsAsIs == nsAsIs
    check shim_choices.splitWords("aB") == @["a", "B"]

  test "splitWords follows separators and case boundaries":
    check splitWords("JsonPretty") == @["Json", "Pretty"]
    check splitWords("HTTPServer") == @["HTTP", "Server"]
    check splitWords("OAuth2Token") == @["OAuth2", "Token"]
    check splitWords("log_level") == @["log", "level"]
    check splitWords("XMLHttpRequest") == @["XML", "Http", "Request"]
    check splitWords("v2") == @["v2"]
    check splitWords("URL") == @["URL"]
    check splitWords("ABC") == @["ABC"]
    check splitWords("ABc") == @["ABc"]
    check splitWords("aB") == @["a", "B"]
    check splitWords("__lead__x") == @["lead", "x"]
    check splitWords("") == newSeq[string]()
    check splitWords("---___ ...") == newSeq[string]()

  test "renderName matches the reference table":
    let cases = [
      ("JsonPretty", "JsonPretty", "jsonpretty", "jsonPretty",
        "JsonPretty", "json_pretty", "json-pretty", "JSON_PRETTY"),
      ("HTTPServer", "HTTPServer", "httpserver", "httpServer",
        "HttpServer", "http_server", "http-server", "HTTP_SERVER"),
      ("OAuth2Token", "OAuth2Token", "oauth2token", "oauth2Token",
        "Oauth2Token", "oauth2_token", "oauth2-token", "OAUTH2_TOKEN"),
      ("log_level", "log_level", "log_level", "logLevel",
        "LogLevel", "log_level", "log-level", "LOG_LEVEL"),
      ("XMLHttpRequest", "XMLHttpRequest", "xmlhttprequest", "xmlHttpRequest",
        "XmlHttpRequest", "xml_http_request", "xml-http-request",
        "XML_HTTP_REQUEST"),
      ("v2", "v2", "v2", "v2", "V2", "v2", "v2", "V2"),
    ]
    for c in cases:
      check renderName(c[0], nsAsIs) == c[1]
      check renderName(c[0], nsLower) == c[2]
      check renderName(c[0], nsCamelCase) == c[3]
      check renderName(c[0], nsPascalCase) == c[4]
      check renderName(c[0], nsSnakeCase) == c[5]
      check renderName(c[0], nsKebabCase) == c[6]
      check renderName(c[0], nsScreamingSnakeCase) == c[7]

  test "intoLiteral renders plain and string-valued enums":
    check intoLiteral(PlainFormat) == @["pfJson", "pfYaml"]
    check intoLiteral(PlainFormat, nsSnakeCase) == @["pf_json", "pf_yaml"]
    check intoLiteral(OutputFormat) == @["json", "yaml", "toml"]
    check intoLiteral(OutputFormat, nsKebabCase) == @["json", "yaml", "toml"]
    check intoLiteral(OutputFormat, nsScreamingSnakeCase) ==
      @["JSON", "YAML", "TOML"]

  test "Literal fromString, $, argHint, and completions":
    let dev = fromString(Env, "dev")
    check $dev == "dev"
    check $fromString(DirectEnv, "rich") == "rich"
    check argHint(Env) == "dev|stage|prod"
    check staticCompletions(Env) == @[
      completion("dev"),
      completion("stage"),
      completion("prod"),
    ]
    check staticCompletionDirectives(Env) == {cdNoFileComp}
    check $literal(Env, "dev") == "dev"
    check $literal(DirectEnv, "plain") == "plain"
    check autoCompletions(Env) == staticCompletions(Env)

    expect ValueError:
      discard fromString(Env, "nope")

    static:
      doAssert not compiles(literal(Env, "nope"))
      doAssert not compiles(literal(DirectEnv, "nope"))

  test "literalType expands to a hidden const plus Literal type":
    check $literal(MyEnv, "alpha") == "alpha"
    check $fromString(MyEnv, "beta") == "beta"
    check argHint(MyEnv) == "alpha|beta"
    check argHint(Format) == "json|yaml|toml"
    check argHint(Format2) == "json|yaml|toml"
    expect ValueError:
      discard fromString(MyEnv, "gamma")

  test "literalType rejects an empty list, duplicates, pipes, and non-strings":
    static:
      doAssert not compiles(block:
        badLiteral(EmptyLit, @[]))
      doAssert not compiles(block:
        badLiteral(EmptyValueLit, @["ok", ""]))
      doAssert not compiles(block:
        badLiteral(DupLit, @["a", "a"]))
      doAssert not compiles(block:
        badLiteral(PipeLit, @["a", "b|c"]))
      doAssert not compiles(block:
        badLiteral(NonStringLit, @[1, 2]))

  test "Choice fromString, $, toEnum, argHint, and completions":
    let info = fromString(LevelArg, "info")
    check $info == "info"
    check toEnum(info) == lvInfo
    check $choice(LevelArg, "warn") == "warn"
    check toEnum(choice(LevelArg, "debug")) == lvDebug
    check argHint(LevelArg) == "debug|info|warn"
    check staticCompletions(LevelArg) == @[
      completion("debug"),
      completion("info"),
      completion("warn"),
    ]
    check staticCompletionDirectives(LevelArg) == {cdNoFileComp}

    expect ValueError:
      discard fromString(LevelArg, "nope")

    static:
      doAssert not compiles(choice(LevelArg, "nope"))

  test "Choice applies NameStyle":
    check $fromString(PrettyCamel, "jsonPretty") == "jsonPretty"
    check toEnum(fromString(PrettyCamel, "httpServer")) == HTTPServer
    check argHint(PrettyCamel) == "jsonPretty|httpServer"

  test "Choice name collisions fail on first use":
    static:
      doAssert not compiles(block:
        discard fromString(Choice[CollisionSnake, nsSnakeCase], "json_data"))
      doAssert not compiles(block:
        discard argHint(Choice[CollisionSnake, nsSnakeCase]))
      doAssert not compiles(block:
        discard staticCompletions(Choice[CollisionSnake, nsSnakeCase]))
      doAssert not compiles(block:
        discard staticCompletions(Choice[CollisionLower, nsLower]))

  test "Option and seq wrap the static values":
    check staticCompletions(Option[Env]) == staticCompletions(Env)
    check staticCompletions(seq[Env]) == staticCompletions(Env)
    check staticCompletions(Option[LevelArg]) == staticCompletions(LevelArg)
    check staticCompletions(seq[LevelArg]) == staticCompletions(LevelArg)
    check staticCompletionDirectives(Option[Env]) == {cdNoFileComp}
    check staticCompletionDirectives(seq[LevelArg]) == {cdNoFileComp}
