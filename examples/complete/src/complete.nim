## Completion showcase: static/dynamic values, Literal flags, and directives.
##
## Build (from repo root):
##   nim c --path:src examples/complete/src/complete.nim
## Run:
##   ./examples/complete/src/complete deploy api --env prod --format json
##   ./examples/complete/src/complete status api
## Completion protocol (what shells call on <TAB>):
##   ./examples/complete/src/complete __complete deploy ""
##   ./examples/complete/src/complete __complete deploy --env ""
##   ./examples/complete/src/complete __complete status ""
## User-facing script (what a human installs in their shell):
##   ./examples/complete/src/complete completion bash
## Expected (deploy):
##   deploying api env=prod format=json workdir=.

import std/options
import std/strutils
import nimbra

# Literal builds a distinct string type with compile-time allowed values.
# The parser validates input and completion offers the values automatically.
literalType Format, @["json", "yaml", "text"]

var env = "dev"
var format = literal(Format, "json")
var workdir = "."

let app = newCommand("deployctl", help = "deployment tool (completion showcase)")

let deploy = newCommand("deploy", help = "deploy a named target")
# Static positional values: the shell asks the binary via __complete, so the
# script never hardcodes this list and stays in sync with the real command.
deploy.setValidArgs(["api", "web", "worker"])
deploy.argLimit = exact(1)

deploy.addFlag("format", format, default = some(format), help = "output format")
# Literal gives json|yaml|text validation/completion with no extra registration.

deploy.addFlag("env", env, short = some('e'), default = some("dev"),
               help = "target environment")
# setFlagCompletion attaches values (with descriptions) to a flag by name.
# It applies to persistent copies too when registered on a root/shared flag.
deploy.setFlagCompletion("env", [
  completion("dev", "local development"),
  completion("staging", "pre-production"),
  completion("prod", "production"),
])

deploy.addFlag("workdir", workdir, help = "project directory")
# cdFilterDirs is a completion directive (from completion_types.nim): it tells
# the shell to offer directories, not regular files. We return no items because
# the shell performs directory filtering; the directive carries the intent.
deploy.setFlagCompletion("workdir",
  proc(ctx: CompletionContext): CompletionResult =
    discard ctx
    completionResult(newSeq[Completion](), directives = {cdFilterDirs}))

deploy.setRun proc(args: seq[string]) =
  # args[0] is the validated target chosen from validArgs by the user.
  let target = if args.len > 0: args[0] else: "<none>"
  echo "deploying ", target, " env=", env, " format=", $format, " workdir=", workdir
app.add deploy

let status = newCommand("status", help = "show target status")
status.argLimit = atMost(1)
# Dynamic positional completion: called on each <TAB> with CompletionContext.
# Returning Completion objects lets us attach descriptions; {cdNoFileComp}
# is the default for the seq[Completion] overload (no filesystem fallback).
status.setValidArgsFunction proc(ctx: CompletionContext): seq[Completion] =
  let prefix = ctx.current.toLowerAscii()
  var items: seq[Completion] = @[
    completion("api", "API service"),
    completion("web", "web frontend"),
    completion("worker", "background worker"),
  ]
  result = @[]
  for item in items:
    # Filter by the current prefix so completion feels responsive/deterministic.
    if prefix.len == 0 or item.value.startsWith(prefix):
      result.add item

status.setRun proc(args: seq[string]) =
  let target = if args.len > 0: args[0] else: "all"
  echo "status: ", target, " (ok)"
app.add status

# `__complete` is the machine protocol: shells call it on <TAB> and read
# candidates/directives from stdout; it exits 0 even on callback errors.
# `completion bash` is the human-facing command that prints an installable
# shell script; that script then invokes `__complete` while you type.
when isMainModule:
  app.executeOrQuit()
