## Notes: a small persistent notes CLI stored as JSON.
##
## Demonstrates: root persistent string flag, subcommand aliases, positional
## text joined from several words, seq flag with separator, changed() to tell
## "flag not given" from an explicit empty/default value, and a custom
## CliError subtype for a missing note id.
##
## Build (from repository root):
##   nim c --path:src examples/notes/src/notes.nim
##
## Run (from repository root, using a repo-local data file):
##   ./examples/notes/src/notes --data examples/notes/notes.json add --tag=work,home "buy milk"
##   ./examples/notes/src/notes --data examples/notes/notes.json ls
##   ./examples/notes/src/notes --data examples/notes/notes.json rm 1
##
## Expected output (ids are stable within the data file):
##   added 1: buy milk ["work","home"]
##   1: buy milk ["work","home"]
##   removed 1

import std/[json, options, os, parseutils, strutils]

import nimbra

type
  NoteNotFoundError = object of CliError ## unknown note id
  InvalidNoteIdError = object of CliError ## bad note id syntax

proc newNoteNotFoundError(id: int): ref NoteNotFoundError =
  (ref NoteNotFoundError)(msg: "note not found: " & $id)

proc newInvalidNoteIdError(raw: string): ref InvalidNoteIdError =
  # Usage error (bad syntax): exit code 2.
  (ref InvalidNoteIdError)(msg: "invalid note id: " & raw, code: 2)

proc loadDb(path: string): JsonNode =
  if fileExists(path): parseFile(path)
  else: %*{"nextId": 1, "notes": []}

proc saveDb(path, text: string; tags: seq[string]; db: JsonNode): int =
  result = db["nextId"].getInt()
  db["notes"].add(%*{"id": result, "text": text, "tags": tags})
  db["nextId"] = %(result + 1)
  writeFile(path, $db)

var
  dataPath = "notes.json"
  tags: seq[string]
  lastParsed: Parsed # set in main so handlers can inspect changed() marks

let root = newCommand("notes", help = "tiny JSON-backed notes")
# Persistent: the flag is registered on root but copied to subcommands added
# afterwards, so `notes add --data ...` and `notes --data ... add` both work.
root.addFlag("data", dataPath, default = some("notes.json"), persistent = true,
             help = "path to the JSON data file")

let addCmd = newCommand("add", help = "add a note", aliases = @["a"])
# seq flag with sep: one --tag=a,b token is split on ',' (empty segments are
# skipped). Repeated mentions append within one parse; the next parse replaces
# again. changed("tag") is true only when the user passed --tag explicitly,
# which lets us distinguish "no tags given" from an explicit empty/cleared
# value like --tag= (sep clears the list but the flag was still present).
addCmd.addFlag("tag", tags, sep = some(','), help = "tags (comma-separated)")
addCmd.argLimit = atLeast(1)
addCmd.setRun proc(args: seq[string]) =
  let
    text = args.join(" ")
    # Use changed() instead of checking tags.len: --tag= with sep makes tags
    # empty but *was* explicitly given, so we keep that empty list.
    noteTags = if lastParsed.changed("tag"): tags else: @["untagged"]
    db = loadDb(dataPath)
    id = saveDb(dataPath, text, noteTags, db)
  echo "added ", id, ": ", text, " ", $(%noteTags)
root.add addCmd

let listCmd = newCommand("list", help = "list notes", aliases = @["ls"])
listCmd.argLimit = exact(0)
listCmd.setRun proc(args: seq[string]) =
  for note in loadDb(dataPath)["notes"]:
    echo note["id"].getInt(), ": ", note["text"].getStr(), " ", $note["tags"]
root.add listCmd

let removeCmd = newCommand("remove", help = "remove a note by id", aliases = @["rm"])
removeCmd.argLimit = exact(1)
removeCmd.setRun proc(args: seq[string]) =
  var id = 0
  # Bad id syntax is a usage error (exit 2); a valid numeric id that does not
  # exist is a domain error (exit 1, NoteNotFoundError below).
  if args[0].len == 0 or parseInt(args[0], id) != args[0].len:
    raise newInvalidNoteIdError(args[0])
  let db = loadDb(dataPath)
  var kept = newJArray()
  for note in db["notes"]:
    if note["id"].getInt() != id:
      kept.add(note)
  if kept.len == db["notes"].len:
    raise newNoteNotFoundError(id)
  db["notes"] = kept
  writeFile(dataPath, $db)
  echo "removed ", id
root.add removeCmd

when isMainModule:
  # Parse once to capture changed() marks; executeOrQuit() parses again but the
  # same tokens produce the same flag values and the same changed() result.
  try:
    lastParsed = root.parse(commandLineParams())
  except CliError:
    discard # executeOrQuit will report the same parse/validation error
  root.executeOrQuit()
