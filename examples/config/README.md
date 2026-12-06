# JSON config defaults (pattern)

This example shows a small **integration pattern** (not a built-in Nimbra feature): pre-scan `argv` for `--config <path>` / `--config=<path>`, load a JSON file, then register flags whose defaults come from that config. Because `addFlag` captures its default at registration time, the config must be read **before** the command tree is built; explicit CLI flags parsed by Nimbra then override those defaults.

## Sample `app.json`

```json
{
  "host": "0.0.0.0",
  "port": 9000,
  "verbose": true
}
```

`examples/config/bad.json` is intentionally invalid JSON (`{broken`) so the broken-config path can be demonstrated with a checked-in file.

## Build and run (from repository root)

```sh
nim c --path:src examples/config/src/config.nim

# no config: compiled-in defaults
./examples/config/src/config serve

# config values become flag defaults
./examples/config/src/config serve --config examples/config/app.json

# explicit CLI flags override config defaults
./examples/config/src/config serve --config examples/config/app.json --port 9090 --verbose=false

# missing / broken config error path
./examples/config/src/config serve --config examples/config/nope.json
./examples/config/src/config serve --config examples/config/bad.json
```

## Sample output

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

$ ./examples/config/src/config serve --config examples/config/nope.json
Error: config file not found: examples/config/nope.json

$ ./examples/config/src/config serve --config examples/config/bad.json
Error: config file is invalid: examples/config/bad.json (examples/config/bad.json(1, 7) Error: string literal as key expected)
```

## What to look at

- `extractConfigPath` pre-scans raw argv for `--config <path>` / `--config=<path>` before any `newCommand`/`addFlag` call, so config values are known when defaults are registered.
- `addFlag` captures its default at registration time (the flag closure stores the default); that is why the config is loaded first and passed as `default = some(cfg.host)` / etc.
- `--config` is still declared as a normal flag so it appears in help and is accepted by parsing; the pre-scan only solves the "defaults must exist before registration" timing.
- `loadConfig` is the pattern's explicit missing/broken-config error path (`file not found` / invalid JSON) using only `std/json`.
- The pre-scan/load happens before the command tree exists, so there is no `executeOrQuit()` boundary yet; the example reports the config error itself and exits with code 1.
- `serve` prints effective values, making the precedence visible: built-in defaults < config file < explicit CLI flags.

Docs: see the main README section "Which flags were set" / flag registration semantics (`README.md`, lines around 150-210) and `src/commands/command.nim` (`addFlag`).
