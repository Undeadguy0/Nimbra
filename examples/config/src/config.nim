## JSON-config defaults pattern for Nimbra (not a built-in Nimbra feature).
## Shows: pre-scan argv for --config before building the command, because
## addFlag captures its default when the flag is registered (see addFlag in
## src/commands/command.nim: it stores the default in the flag closure).
##
## Build (from repository root):
##   nim c --path:src examples/config/src/config.nim
## Run:
##   ./examples/config/src/config serve
##   ./examples/config/src/config serve --config examples/config/app.json
##   ./examples/config/src/config serve --config examples/config/app.json --port 9090 --verbose=false
##   ./examples/config/src/config serve --config examples/config/nope.json
##   ./examples/config/src/config serve --config examples/config/bad.json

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
  ## Small JSON config: {"host": "...", "port": 8080, "verbose": true}.
  ## Missing/broken files are reported explicitly (pattern-level error path).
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

    # 2) Build the command after config is known. addFlag captures defaults now,
    # so config values must be loaded before registration; CLI flags parsed later
    # by Nimbra override these defaults.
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
