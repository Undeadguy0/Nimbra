# complete

Demonstrates Nimbra's dynamic shell completion: static positional `validArgs`, a `Literal`-typed flag with automatic values, flag value completion with descriptions, a dynamic `validArgsFunction` returning `Completion` objects, and a path-ish flag that emits the `cdFilterDirs` directive.

## Build and run

From the repository root:

```sh
nim c --path:src examples/complete/src/complete.nim

# Normal command runs
./examples/complete/src/complete deploy api --env prod --format json
./examples/complete/src/complete status api

# Completion protocol (what the shell script calls on <TAB>)
./examples/complete/src/complete __complete deploy ""
./examples/complete/src/complete __complete deploy --env ""
./examples/complete/src/complete __complete status "w"
./examples/complete/src/complete __complete deploy --workdir ""
./examples/complete/src/complete __complete deploy --format ""

./examples/complete/src/complete completion bash
```

## Sample output

```text
$ ./examples/complete/src/complete deploy api --env prod --format json
deploying api env=prod format=json workdir=.

$ ./examples/complete/src/complete status api
status: api (ok)

$ ./examples/complete/src/complete __complete deploy ""
api
web
worker
:nofile

$ ./examples/complete/src/complete __complete deploy --env ""
dev	local development
staging	pre-production
prod	production
:nofile

$ ./examples/complete/src/complete __complete deploy --workdir ""
:dirs

$ ./examples/complete/src/complete __complete status "w"
web	web frontend
worker	background worker
:nofile
```

## What to look at

- `setValidArgs` on `deploy` stores static positional candidates; `__complete` serves them so shell scripts never hardcode values.
- `literalType Format` makes `--format` self-validating and auto-completable (`json|yaml|text`) with no manual registration.
- `setFlagCompletion("env", ...)` attaches described values to a flag; the protocol prints `value<TAB>description`.
- `setValidArgsFunction` on `status` computes `Completion` objects from `CompletionContext.current`, showing dynamic filtering.
- The `--workdir` completion returns `completionResult(..., directives = {cdFilterDirs})` — a directive from `completion_types.nim` that tells the shell to complete directories.
- `__complete` is the machine protocol (shells call it on TAB). `completion bash` prints the human-installable script that invokes `__complete`.

Docs: see the "Dynamic completion" section in the main README.
