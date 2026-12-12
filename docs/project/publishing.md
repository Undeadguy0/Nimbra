# Publishing to Nimble

The official Nimble package list is the
[nim-lang/packages](https://github.com/nim-lang/packages) repository: a single
`packages.json` array with one object per package. An entry there is what makes
`nimble install nimbra` work and what feeds
[nimble.directory](https://nimble.directory) and
[nimpkgs.org](https://nimpkgs.org).

Nimbra is **not listed yet**. Until the entry is merged, the only install that
works is the git URL:

```sh
nimble install 'https://github.com/Undeadguy0/Nimbra@#master'
```

This page keeps the exact entry to submit and the steps around it, so the pull
request does not have to be reconstructed from memory.

## Before submitting

- `.nimble` file in the repository root, package installs on the latest Nim
  release. `nimble check` must pass.
- License covers every file. Nimbra is MIT; the registry rejects packages with
  unlicensed files.
- The name is unique and specific: `nimbra` is free.
- **A git tag.** Nimble reads versions from git tags, not from the `version`
  field in `nimbra.nimble`. Without a tag the resolver installs `#head` and
  reports version `0.0.0`:

  ```sh
  git tag v0.5.0
  git push origin v0.5.0
  ```

- A live documentation URL. The `doc` field below points at GitHub Pages, which
  only exists after the `Docs` workflow has deployed once. Drop that line if you
  submit before then, and add it in a follow-up pull request.
- A contact email for the pull request description. It is not a field in
  `packages.json` (only a couple of entries carry an `author` key), but the
  registry README asks for one.

## The entry

Append this object to the end of the array in `packages.json`; the file is not
sorted strictly, so the end is the usual place:

```json
{
  "name": "nimbra",
  "url": "https://github.com/Undeadguy0/Nimbra.git",
  "method": "git",
  "tags": [
    "cli", "command-line", "commandline", "framework", "cobra",
    "subcommands", "flags", "arguments", "parsing",
    "help", "completion", "shell-completion"
  ],
  "description": "A CLI framework inspired by Go-Cobra: subcommands, flags, typed parsing, help, completion, hooks",
  "license": "MIT",
  "web": "https://github.com/Undeadguy0/Nimbra",
  "doc": "https://undeadguy0.github.io/Nimbra/nimbra.html"
}
```

`tags` and `web` are what people search by; `doc` is the only field that links
the API reference. None of the three is required by the schema, which is why
`nimble publish` produces a weaker entry than a hand-written one.

## Steps

1. Fork `nim-lang/packages` and create a branch.
2. Add the object above to `packages.json` and validate the result:

   ```sh
   python3 -m json.tool packages.json > /dev/null
   ```

3. Open the pull request. A description that answers the review up front:

   > Adds `nimbra`, a CLI framework inspired by Go-Cobra (repository:
   > https://github.com/Undeadguy0/Nimbra). MIT licensed, `.nimble` in the root,
   > tagged `v0.5.0`, installs with the latest Nim release. CI covers Linux,
   > macOS and Windows on Nim 2.2.10 and 2.4.2. API docs:
   > https://undeadguy0.github.io/Nimbra/nimbra.html

4. Optionally, from the package root:

   ```sh
   nimble publish
   ```

   It derives an entry from `nimbra.nimble`, forks the registry, and opens the
   pull request for you (it asks for a GitHub token). The generated entry has no
   `tags`, `web`, or `doc`, so the manual route is worth the extra minute.

## After the merge

```sh
nimble search nimbra
nimble install nimbra
```

`nimble search` may need a refreshed package list; `nimble install` should
report `nimbra-0.5.0`. Then replace the git URL in `README.md`,
`README.ru.md`, and [Getting started](../getting-started.md) with the plain
`nimble install nimbra`, and drop the "not listed yet" paragraph at the top of
this page.

A package can be delisted if its URL stops working, so keep the repository
public and the default branch installable.

## See also

- [Contributing](contributing.md).
- [Repository layout](structure.md).
- [Documentation index](../README.md).
