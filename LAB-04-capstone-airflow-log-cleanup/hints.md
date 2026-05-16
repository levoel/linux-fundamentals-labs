# Hints — подсказки без spoilers

Если ты застрял на конкретной части — посмотри сюда. Hints дают **направление**, не готовое решение.

---

## Step 1: Setup

**Q**: `setup.sh` падает с ошибкой `touch: invalid option -- d`.

**A**: На macOS `touch -d` имеет другой синтаксис. Используй Linux/WSL2 или установи `coreutils` через brew (`brew install coreutils` + использовать `gtouch`).

---

## Step 2: Implementation

### Минимальный happy path

**Q**: Как найти файлы старше N дней?

**A**: `find DIR -mtime +N`. Знак `+` = "более N дней". Без знака = "точно N", `-N` = "менее N". Проверь с `find /tmp/mock-airflow-logs -name '*.log' -mtime +7`.

---

**Q**: gzip требует что-то specific?

**A**: По умолчанию `gzip file.log` -> создаёт `file.log.gz` и удаляет оригинал. `-9` максимальная компрессия.

---

### Безопасное обращение с именами файлов

**Q**: В тесте есть файл `task with spaces and special chars (v2).log`. Мой `for f in $(find ...)` ломается на нём.

**A**: Используй `find -print0` + `mapfile -t -d ''` + `for f in "${OLD_LOGS[@]}"`. Подробности — урок 19.3.

---

### Парсинг аргументов

**Q**: getopts не поддерживает --long-options.

**A**: Используй `while` + `case` для парсинга. Каждый case либо `shift 2` (опция со значением), либо `shift` (boolean). Урок 17.4 имеет шаблон.

---

### Idempotency

**Q**: Запускаю второй раз — скрипт пытается сжимать .gz файлы.

**A**: Добавь `-not -name '*.gz'` в find. Это исключает уже сжатые файлы.

---

### Lock

**Q**: Как сделать lock-файл, чтобы два инстанса не работали параллельно?

**A**: `exec 9>LOCKFILE; flock -n 9 || exit 2`. Подробности — урок 17.3.

---

### Set -u и опциональные переменные

**Q**: Скрипт падает с `SLACK_WEBHOOK: unbound variable`.

**A**: Используй `${SLACK_WEBHOOK:-}` для безопасного дефолта. С `set -u` обращение к необъявленной переменной — ошибка, кроме как через `:-`, `:=`, `:?`, `:+`.

---

### local + cmd substitution

**Q**: shellcheck выдаёт SC2155 на `local var=$(cmd)`.

**A**: `local` маскирует exit code `$()`. Раздели на две строки:

```bash
# Плохо:
local data=$(curl ...)

# Хорошо:
local data
data=$(curl ...)
```

---

### shellcheck warnings

**Q**: SC2086 — Double quote to prevent globbing and word splitting.

**A**: Любая переменная в shell должна быть в double quotes: `echo "$var"`, не `echo $var`. Особенно важно для file paths.

---

### trap не срабатывает

**Q**: Tmpdir не удаляется, даже когда есть `trap 'rm -rf $TMPDIR' EXIT`.

**A**: Проверь:
1. trap ставится **после** mktemp, не до.
2. С `set -u` — `${TMPDIR:-}` если переменная может быть пустой.
3. Внутри trap — кавычки: `rm -rf "$TMPDIR"`.

---

## Step 3: Bats tests

**Q**: bats тест с `source ./cleanup.sh` запускает main и завершает скрипт.

**A**: Оберни main в конце:

```bash
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
```

Это идиоматический паттерн (Python-like `if __name__ == '__main__'`).

---

**Q**: Как протестировать функцию которая печатает на stderr?

**A**: bats имеет `run cmd`, который захватывает stderr тоже:

```bash
@test "logs to stderr" {
    run log INFO "msg"
    [[ "$output" =~ "INFO" ]]
}
```

`$output` — combined stdout+stderr. Если нужно различать — посмотри `output_to_file` опции в bats-assert library.

---

## Step 4: systemd

**Q**: `systemctl status airflow-log-cleanup.timer` показывает inactive после `start`.

**A**: Это нормально для timers: после reload "inactive (waiting)" — это OK, означает waiting for next trigger. "Inactive (dead)" — проблема, скорее всего syntax error в timer. Проверь `systemd-analyze verify`.

---

**Q**: Service запустился, но скрипт не выполняется.

**A**: Проверь:
1. **Абсолютный путь** в `ExecStart=` (systemd не использует PATH).
2. **Права** — `chmod +x /opt/.../cleanup.sh`.
3. **User** в `User=` существует и имеет права на script + log dir.
4. `journalctl -u airflow-log-cleanup -n 50` — что в логах?

---

**Q**: `OnCalendar=*-*-* 03:00:00` не работает, ошибка "Failed to parse calendar".

**A**: Возможно, опечатка. Проверь через `systemd-analyze calendar 'YOUR_EXPRESSION'`. Должен показать "Next elapse: ...". Если не показывает — синтаксис неверный.

---

**Q**: На моей dev-машине нет /var/run или нет прав туда писать.

**A**: В нашем reference solution есть fallback:

```bash
LOCKFILE="/var/run/${SCRIPT_NAME%.sh}.lock"
[ ! -w "/var/run" ] 2>/dev/null && LOCKFILE="/tmp/${SCRIPT_NAME%.sh}.lock"
```

В production правильнее держать lockfile в `/run` (systemd-managed, всегда есть). Для dev — `/tmp` нормально.

---

## General debugging

**Q**: Скрипт падает, но не понятно где.

**A**: Используй xtrace:

```bash
bash -x ./cleanup.sh --dry-run --log-dir /tmp/mock-airflow-logs
```

Видишь каждую команду с раскрытыми переменными. Найди последнюю выполненную перед ошибкой.

Или добавь в скрипт:

```bash
PS4='+ ${BASH_SOURCE}:${LINENO}: '
set -x
```

В нужном месте, и `set +x` чтобы выключить.

---

**Q**: Не понятно, как тестировать без sudo.

**A**: Большая часть теста — на /tmp/mock-airflow-logs, не на /var/log/airflow. sudo нужен только для:
1. systemd unit deploy в `/etc/systemd/system/`.
2. Иногда `/var/run/lockfile.lock` (см. fallback в hints выше).

Если совсем нет sudo — пропусти Step 4 (systemd), focus на скрипте + тестах. Это уже большая часть работы.

---

## Если совсем тупик

Посмотри `reference-solution/cleanup.sh`. **Не копируй**. Прочитай, попытайся понять каждую строку. Закрой, и попробуй написать свою версию по памяти, понимая принципы. Это лучше учит, чем copy-paste.

Удачи! Это финальный capstone, и после него ты — настоящий Junior DE по части Linux/bash.
