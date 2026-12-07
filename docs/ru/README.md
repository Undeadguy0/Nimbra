# Документация Nimbra

Nimbra — библиотека для написания CLI-приложений на Nim, вдохновлённая
[Cobra](https://github.com/spf13/cobra) и
[Cligen](https://github.com/c-blake/cligen). Она даёт дерево команд,
POSIX-разбор флагов, хуки жизненного цикла, автодополнение оболочки и два способа
объявить команду: явно через `newCommand` или декларативно через
`defineCommand`.

Английская документация — основная и полная. Русские страницы — перевод
выбранных разделов.

## Начать

- [Быстрый старт](getting-started.md) — установка, первая команда, сборка и запуск.
- [Команды и флаги](guide/commands.md) — явный API: `newCommand`, `addFlag`,
  `argLimit`, `setRun`.
- [Примеры](../../examples/README.md) — восемь запускаемых программ.
- [API reference](https://undeadguy0.github.io/Nimbra/) — генерируется из
  doc-комментариев исходников.

## Полная документация (English)

- [Оглавление](../README.md)
- [Getting started](../getting-started.md)
- [Parsing rules](../guide/parsing.md)
- [Declarative commands](../guide/define-command.md)
- [Help and version](../guide/help-and-version.md)
- [Error handling](../guide/error-handling.md)
- [Hooks and async](../guide/hooks-and-async.md)
- [Completion](../guide/completion.md)
- [Path flags](../guide/path-flags.md)
- [Configuration pattern](../guide/config-pattern.md)

## Проект

- [Структура репозитория](../project/structure.md)
- [Планы](../project/roadmap.md)
- [Участие в разработке](../project/contributing.md)

## См. также

- [README на русском](../../README.ru.md).
- [Оглавление английской документации](../README.md).
