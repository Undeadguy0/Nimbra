# Contributing

## Build and test

```sh
nimble install -y --depsOnly
nimble test
nimble examples
nimble check
```

`nimble test` runs the full suite through `tests/all_tests.nim`. `nimble examples`
builds all eight programs under `examples/`.

To run a single test module, compile it directly:

```sh
nim c -r --path:src tests/test_parse.nim
```

## Documentation

- English is canonical. `docs/` is written in English.
- The Russian landing page is `README.ru.md`; translated docs live in
  `docs/ru/` and mirror only pages that actually exist in Russian.
- Every fenced `nim` block in `README.md` and `docs/` must compile. A partial
  snippet that cannot compile alone must start with the exact line
  `# excerpt`; the docs test skips those.
- Use relative links. From `docs/guide/foo.md`, an example is
  `../../examples/<name>/README.md` and the index is `../README.md`.
- Do not use absolute paths into a temporary directory in user-facing
  documentation. Use relative paths or `<repo>` placeholders.

The docs tests check code blocks and links:

```sh
nim c -r --path:src tests/test_docs.nim
```

## API documentation

API docs are generated from source doc comments:

```sh
nim doc --project --index:on --outdir:docs/api src/nimbra.nim
```

`docs/api/` is generated and must stay out of git. The GitHub Actions workflow
builds it on every push to `master` and publishes it to GitHub Pages.

Write doc comments in the source next to the declaration. Both English and
Russian comments are used in the source today; keep the language consistent with
the surrounding file.

## Pull requests

- Keep changes focused and add or update tests for behavior changes.
- Run `nimble test`, `nimble examples`, and `nimble check` before opening a PR.
- Do not commit generated files, editor state, local `*.techspec` files, or
  example data files.
- When you change a public API, update the affected guide page and the module
  reference in [Repository layout](structure.md).

## See also

- [Repository layout](structure.md).
- [Roadmap](roadmap.md).
- [Publishing to Nimble](publishing.md).
- [Documentation index](../README.md).
