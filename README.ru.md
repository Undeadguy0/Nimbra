![Логотип Nimbra](Nimbra_logo.jpg)

# Nimbra

[English](README.md) | [Русский](README.ru.md)

Nimbra — библиотека для написания CLI-приложений на Nim. Она вдохновлена
[Cobra](https://github.com/spf13/cobra) и
[Cligen](https://github.com/c-blake/cligen): дерево команд, POSIX-разбор флагов,
хуки жизненного цикла, автодополнение оболочки и два способа объявить команду —
явно через `newCommand` или декларативно через `defineCommand`.

## Возможности

- Вложенные команды, алиасы и persistent-флаги (наследуемые дочерними командами).
- POSIX-разбор: флаги между позиционными, короткие кластеры, `--`, `--name=value`.
- Автоматические `--help` и `--version` с секциями `Flags:` / `Global Flags:`.
- Хуки жизненного цикла: локальные и persistent, синхронные и асинхронные.
- Ошибки через исключения или `Result`, единые коды выхода.
- Динамическое автодополнение для bash, zsh, fish, PowerShell и Nushell.
- Типизированные path-флаги: `DirPath`, `FilePath`, `SymPath`, `FreePath`.

## Установка

```sh
nimble install nimbra
```

Нужен Nim 2.2.10 или новее. Зависимость `results` ставится через `nimble`
автоматически. Для сборки обычным `nim c` добавьте `src` Nimbra в путь поиска
(`--path:<nimbra>/src`).

## Быстрый старт

```nim
import std/options
import nimbra

var loud = false

let app = newCommand("greet", help = "print a greeting")
app.addFlag("loud", loud, short = some('l'), help = "uppercase the name")
app.argLimit = atMost(1)

app.setRun proc(args: seq[string]) =
  let who = if args.len == 0: "world" else: args[0]
  echo (if loud: "HELLO, " else: "Hello, "), who

when isMainModule:
  app.executeOrQuit()
```

```sh
nimble install nimbra
nim c app.nim
./app --loud Ann
HELLO, ANN
```

`executeOrQuit()` — единственная граница процесса: она разбирает argv, запускает
хуки и обработчик, печатает CLI-ошибки в stderr и выходит с нужным кодом.

## Документация

Полные руководства и API находятся в [`docs/`](docs/README.md) (на английском).
По-русски переведены:

- [Быстрый старт](docs/ru/getting-started.md)
- [Команды и флаги](docs/ru/guide/commands.md)
- [Оглавление документации](docs/ru/README.md)
- [API reference](https://undeadguy0.github.io/Nimbra/) (генерируется из исходников)

## Примеры

В [`examples/`](examples/README.md) восемь запускаемых программ, покрывающих
публичный API: `hello`, `notes`, `complete`, `errors`, `hooks_async`, `paths`,
`config`, `simple_calc`.

```sh
nimble examples
```

## Проект

- [Структура репозитория](docs/project/structure.md)
- [Планы](docs/project/roadmap.md)
- [Участие в разработке](docs/project/contributing.md)

## Лицензия

MIT. См. [LICENSE](LICENSE).
