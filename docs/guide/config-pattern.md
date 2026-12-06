# Configuration pattern

Nimbra does not have a built-in configuration system. This page shows a small
integration pattern: pre-scan argv for `--config`, load a JSON file, then
register flags whose defaults come from that config.

The key constraint is that `addFlag` captures its default at registration time.
Configuration values must therefore be known **before** the command tree is
built. Explicit CLI flags parsed by Nimbra then override the config defaults.

Source: [`examples/config`](../../examples/config/README.md).

## Precedence

```text
built-in defaults  <  config file  <  explicit CLI flags
```

## Why a pre-scan

`addFlag` stores the default in the flag's closure when you register it. If you
parse `--config` only through Nimbra, the command tree already exists and its
defaults are frozen. The pattern reads `--config` from raw
`commandLineParams()` first, then builds the tree.

## Program

```nim
import std/[json, os, options, strutils]
import nimbra

type AppConfig = object
  host: string
  port: int
  verbose: bool

proc defaultConfig(): AppConfig =
  AppConfig(host: "127.0.0.1", port: 8080, verbose: false)

proc extractConfigPath(argv: seq[string]): string =
  ## Pre-scan: runs before newCommand/addFlag so config defaults are known at
  ## registration time. Handles `--config <path>` and `--config=<path>`.
  for i in 0 ..< argv.len:
    let arg = argv[i]
    if arg == "--config":
      if i + 1 >= argv.len:
        raise newException(CliError, "--config requires a path")
      return argv[i + 1]
    if arg.startsWith("--config="):
      let value = arg["--config=".len .. ^1]
      if value.len == 0:
        raise newException(CliError, "--config requires a path")
      return value

proc loadConfig(path: string): AppConfig =
  if not fileExists(path):
    raise newException(CliError, "config file not found: " & path)
  var node: JsonNode
  try:
    node = parseFile(path)
    if node.kind != JObject:
      raise newException(CliError, "config file must contain a JSON object: " & path)
    result = defaultConfig()
    if node.hasKey("host"): result.host = node["host"].getStr
    if node.hasKey("port"): result.port = node["port"].getInt
    if node.hasKey("verbose"): result.verbose = node["verbose"].getBool
  except CliError:
    raise
  except CatchableError as e:
    raise newException(CliError, "config file is invalid: " & path & " (" & e.msg & ")")

when isMainModule:
  try:
    # 1) Pre-scan raw argv before building the command tree.
    let configPath = extractConfigPath(commandLineParams())
    let cfg = if configPath.len == 0: defaultConfig() else: loadConfig(configPath)

    # 2) Build the command after config is known. addFlag captures defaults now.
    var host = cfg.host
    var port = cfg.port
    var verbose = cfg.verbose
    var configOpt = configPath

    let root = newCommand("app", help = "JSON-config defaults pattern")
    let serve = newCommand("serve", help = "Show effective server settings")
    serve.addFlag("config", configOpt, default = some(configPath),
      help = "JSON config file (pre-scanned before registration)")
    serve.addFlag("host", host, default = some(cfg.host), help = "listen host")
    serve.addFlag("port", port, default = some(cfg.port), help = "listen port")
    serve.addFlag("verbose", verbose, default = some(cfg.verbose), short = some('v'),
      help = "verbose output")
    serve.setRun do (args: seq[string]):
      echo "host=", host
      echo "port=", port
      echo "verbose=", verbose
      echo "config=", (if configOpt.len == 0: "(none)" else: configOpt)
    root.add(serve)
    root.executeOrQuit()
  except CliError as e:
    stderr.writeLine("Error: " & e.msg)
    quit(1)
```

## Sample config

`examples/config/app.json`:

```json
{
  "host": "0.0.0.0",
  "port": 9000,
  "verbose": true
}
```

`examples/config/bad.json` is intentionally invalid (`{broken`) so the broken
path can be demonstrated with a checked-in file.

## Run

```sh
nim c --path:src examples/config/src/config.nim

./examples/config/src/config serve
./examples/config/src/config serve --config examples/config/app.json
./examples/config/src/config serve --config examples/config/app.json --port 9090 --verbose=false
./examples/config/src/config serve --config examples/config/nope.json
./examples/config/src/config serve --config examples/config/bad.json
```

```text
$ ./examples/config/src/config serve
host=127.0.0.1
port=8080
verbose=false
config=(none)

$ ./examples/config/src/config serve --config examples/config/app.json
host=0.0.0.0
port=9000
verbose=true
config=examples/config/app.json

$ ./examples/config/src/config serve --config examples/config/app.json --port 9090 --verbose=false
host=0.0.0.0
port=9090
verbose=false
config=examples/config/app.json
```

## Error handling before the tree exists

The config is loaded before `newCommand`, so there is no `executeOrQuit()`
boundary yet. The example reports config errors itself and exits 1:

```text
$ ./examples/config/src/config serve --config examples/config/nope.json
Error: config file not found: examples/config/nope.json
```

Once the tree exists, keep the normal rule: raise `CliError` and let
`executeOrQuit()` own the process boundary.

## See also

- [Commands and flags](commands.md) — `addFlag` defaults.
- [Parsing rules](parsing.md) — explicit CLI values override defaults.
- [Error handling](error-handling.md).
- [Example source](../../examples/config/src/config.nim).
