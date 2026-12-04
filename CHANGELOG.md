# Changelog

## 0.3.0

### Breaking changes

- A command with no run handler prints help and exits 0. A leaf used to accept arguments and exit 0 without output. A parent with subcommands and no positionals already printed help; a required flag on such a command no longer raises `MissingFlagError`.
- A `seq` flag replaces its current value on the first mention in a parse. Later mentions in the same parse append. Values no longer accumulate across `parse` / `execute` calls, and a default is used only when the flag is absent.

### Changes

- `-h` / `--help` and `-V` / `--version` accept `=`, clusters, and a false value. The last mention wins. Help still wins over version and over required flags when the final value is true.

### Internal

- `Flag.onValue` now takes `(raw: string, first: bool)`. `Flag` is not re-exported from `nimbra.nim`.

### Ломающие изменения

- Команда без обработчика run печатает help и выходит с 0. Лист раньше принимал аргументы и выходил с 0, ничего не печатая. Родитель с подкомандами и без позиционных уже печатал help; обязательный флаг такой команды больше не даёт `MissingFlagError`.
- `seq`-флаг при первом упоминании в одном разборе заменяет текущее значение. Следующие упоминания в том же разборе дописывают. Значения больше не копятся между вызовами `parse` / `execute`, default используется только когда флага не было.

### Изменения

- `-h` / `--help` и `-V` / `--version` принимают `=`, работают в кластерах и понимают false. Последнее упоминание побеждает. Help по-прежнему важнее version и обязательных флагов, если итоговое значение true.

### Внутреннее

- `Flag.onValue` теперь принимает `(raw: string, first: bool)`. `Flag` не реэкспортируется из `nimbra.nim`.
