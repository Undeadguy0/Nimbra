# hello

A minimal Cobra-style CLI built with the explicit `newCommand` / `addFlag` / `setRun` API: one bool flag, one optional positional argument, and a default value handled in the run handler.

## Build and run

From the repository root:

```sh
nim c --path:src examples/hello/src/hello.nim

./examples/hello/src/hello
./examples/hello/src/hello Ann
./examples/hello/src/hello -l Ann
./examples/hello/src/hello --loud=false Ann
./examples/hello/src/hello --help
```

## Sample output

```text
$ ./examples/hello/src/hello
Hello, world!

$ ./examples/hello/src/hello Ann
Hello, Ann!

$ ./examples/hello/src/hello -l Ann
HELLO, ANN!

$ ./examples/hello/src/hello --loud=false Ann
Hello, Ann!

$ ./examples/hello/src/hello --help
Print a greeting.

Usage:
  hello [flags]

Flags:
  -l, --loud  Uppercase the greeting.
  -h, --help  show this help
```

## What to look at

- `var loud` is top-level: `addFlag` stores an address, so the variable must outlive parsing/execute (a local in a builder proc would dangle).
- `addFlag("loud", loud, short = some('l'), ...)` registers a bool flag; bool flags take no value (`-l` means true), but `--loud=false` is accepted as an explicit value.
- `argLimit = atMost(1)` makes the name optional while rejecting extra positionals before the handler runs.
- `setRun` owns the default (`world`) because "no argument" is a valid user choice, not missing parsed data.

Docs: see the main README "Flags" and "Arguments / argLimit" sections (`README.md`); a dedicated guide page can live under `docs/guide/` later.
