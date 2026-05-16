# LAB-04: Capstone — Airflow log cleanup production script

**Время выполнения**: 60-90 минут.

**Цель**: реализовать production-grade bash-скрипт для maintenance Airflow logs, с systemd-deployment, тестами и Slack-нотификациями. Это финальный capstone курса Linux for Junior DE.

**Что узнаешь**:
- Применение всех bash patterns из модулей 16-18 на реальной задаче.
- Architecture production-bash скрипта (helpers + core + main).
- systemd service + timer для scheduled jobs.
- Idempotency через атомарные операции и find filters.
- shellcheck + bats workflow.
- Реалистичный day-1 DE-workflow.

---

## Prerequisites

- Linux машина (Ubuntu 24.04 / Debian 13) или macOS с brew-bash 4+.
- sudo access (для systemd-unit-deployment).
- Прошёл модули 16-18 курса.

Установка зависимостей:

```bash
# Ubuntu/Debian:
sudo apt update
sudo apt install -y bash gzip findutils coreutils curl jq shellcheck bats

# (опционально для real S3 tests):
sudo apt install -y awscli

# macOS:
brew install bash gzip findutils coreutils curl jq shellcheck bats-core
```

---

## Сценарий

Ты — Junior Data Engineer на новой работе. Tech lead Alice дала ticket **AIRFLOW-1247**:

> Production Airflow worker падает каждые ~3 часа — disk full на `/var/log/airflow`. Каждый DAG run пишет ~50 MB логов, retention нет. Через неделю на server (500 GB) полно мусора.
>
> **Напиши maintenance bash-script**, который:
> 1. Находит лог-файлы старше 7 дней в `/var/log/airflow/`.
> 2. Сжимает их через gzip.
> 3. Опционально (через flag) переносит в S3-архив.
> 4. Slack-нотификация в `#airflow-alerts` с stats.
> 5. Запускается daily через systemd timer в 03:00.
>
> Production-grade: `set -euo pipefail`, trap cleanup, journalctl logs, idempotent, `--dry-run`. Тесты через bats, shellcheck clean.

---

## Step 1: Setup mock environment (5 min)

### 1.1 Создай mock airflow logs

В lab есть `mock-environment/setup.sh`:

```bash
cd labs/LAB-04-capstone-airflow-log-cleanup
bash mock-environment/setup.sh
```

Это создаст `/tmp/mock-airflow-logs/` с:
- 50 файлами `dag_*.log` старше 7 дней (eligible для cleanup).
- 30 файлами `dag_*.log` новее 7 дней (keep).
- 5 файлами `.log.gz` (already compressed — не трогать).
- Один файл с пробелом в имени (`task with spaces.log`) — проверить NULL-safety.

### 1.2 Verify

```bash
ls /tmp/mock-airflow-logs/ | wc -l
# Ожидается ~86 файлов

# Старые .log:
find /tmp/mock-airflow-logs/ -name '*.log' -mtime +7 -not -name '*.gz' | wc -l
# Ожидается ~50

# Новые (keep):
find /tmp/mock-airflow-logs/ -name '*.log' -mtime -7 | wc -l
# Ожидается ~30
```

---

## Step 2: Создай cleanup.sh (40 min)

### 2.1 Minimal happy path

В директории `labs/LAB-04-capstone-airflow-log-cleanup/`:

```bash
nano cleanup.sh   # или vim, или $EDITOR
```

Начни с минимума по acceptance criteria. Не копируй reference solution! Пиши сам, используя курс как справочник.

**Skeleton подсказка** (из урока 19.2):

```bash
#!/bin/bash
# 1. Preamble
set -euo pipefail
IFS=$'\n\t'

# 2. Constants
readonly SCRIPT_NAME=$(basename "$0")

# 3. Defaults
LOG_DIR="/var/log/airflow"
RETENTION_DAYS=7
DRY_RUN=false
# ... остальные

# 4. Helpers
usage() { ... }
log() { ... }
slack_notify() { ... }
cleanup() { ... }

# 5. Core
parse_args() { ... }
acquire_lock() { ... }
find_old_logs() { ... }
compress_logs() { ... }
upload_to_s3() { ... }
report_stats() { ... }

# 6. Main
main() {
    parse_args "$@"
    acquire_lock
    TMPDIR=$(mktemp -d)
    trap cleanup EXIT
    
    find_old_logs
    compress_logs
    upload_to_s3
    report_stats
}

main "$@"
```

### 2.2 Iterative testing

Не пиши весь скрипт сразу. После каждой добавленной функции — test.

```bash
chmod +x cleanup.sh

# Dry-run на mock:
./cleanup.sh --dry-run --log-dir /tmp/mock-airflow-logs --verbose

# Real run:
./cleanup.sh --log-dir /tmp/mock-airflow-logs --verbose

# Verify:
ls /tmp/mock-airflow-logs/ | head -20
# Старые .log должны стать .gz, новые остались .log

# Idempotency:
./cleanup.sh --log-dir /tmp/mock-airflow-logs
# Output: "Found 0 candidate files"
```

### 2.3 shellcheck

После того как скрипт работает:

```bash
shellcheck cleanup.sh
```

Все warnings — исправь или явно `# shellcheck disable=SC...` с комментарием почему. Цель — clean output.

### 2.4 Comparison с reference

Если застрял или хочешь сравнить — посмотри `reference-solution/cleanup.sh`. Но **не копируй** — попытайся разобраться, почему reference сделан именно так, и применить идеи к своему коду.

---

## Step 3: Bats tests (15 min)

### 3.1 Создай test_cleanup.bats

```bash
nano test_cleanup.bats
```

Минимум 5 тестов:

```bash
setup() {
    source ./cleanup.sh
    TEST_DIR=$(mktemp -d)
}

teardown() {
    rm -rf "$TEST_DIR"
}

@test "log function writes to stderr" {
    run log INFO "test"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "INFO" ]]
}

@test "find_old_logs empty dir returns 0 files" {
    LOG_DIR="$TEST_DIR"
    RETENTION_DAYS=7
    find_old_logs
    [ "${#OLD_LOGS[@]}" -eq 0 ]
}

@test "find_old_logs excludes .gz" {
    LOG_DIR="$TEST_DIR"
    RETENTION_DAYS=0
    touch "$TEST_DIR/keep.log.gz" "$TEST_DIR/process.log"
    touch -d '2 days ago' "$TEST_DIR/keep.log.gz" "$TEST_DIR/process.log"
    
    find_old_logs
    [ "${#OLD_LOGS[@]}" -eq 1 ]
    [[ "${OLD_LOGS[0]}" =~ "process.log" ]]
}

@test "parse_args sets --dry-run flag" {
    DRY_RUN=false
    parse_args --dry-run --log-dir "$TEST_DIR"
    [ "$DRY_RUN" = "true" ]
}

@test "parse_args rejects non-numeric retention" {
    run parse_args --retention-days abc --log-dir "$TEST_DIR"
    [ "$status" -ne 0 ]
}
```

**Важно**: чтобы `source ./cleanup.sh` не выполнял `main`, оберни последнюю строку:

```bash
# В конце cleanup.sh:
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
```

### 3.2 Запуск

```bash
bats test_cleanup.bats
```

Все 5 passed — отлично.

---

## Step 4: systemd deployment (15 min)

### 4.1 Service unit

```bash
sudo nano /etc/systemd/system/airflow-log-cleanup.service
```

```ini
[Unit]
Description=Airflow log cleanup
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
User=$USER
Group=$USER

ExecStart=/path/to/your/lab/cleanup.sh --log-dir /tmp/mock-airflow-logs --retention-days 7 --verbose

StandardOutput=journal
StandardError=journal
SyslogIdentifier=airflow-log-cleanup

# Resource limits
MemoryMax=512M

# Security
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
```

Замени `$USER` и `/path/to/your/lab/cleanup.sh` на реальные значения.

### 4.2 Timer unit

```bash
sudo nano /etc/systemd/system/airflow-log-cleanup.timer
```

```ini
[Unit]
Description=Daily Airflow log cleanup timer

[Timer]
# Для теста — каждые 2 минуты (поменяй на 03:00 для production)
OnCalendar=*:0/2
RandomizedDelaySec=30
Persistent=true
Unit=airflow-log-cleanup.service

[Install]
WantedBy=timers.target
```

### 4.3 Validate

```bash
sudo systemd-analyze verify /etc/systemd/system/airflow-log-cleanup.service
sudo systemd-analyze verify /etc/systemd/system/airflow-log-cleanup.timer
```

Должно пройти без ошибок.

### 4.4 Enable + start

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now airflow-log-cleanup.timer

# Verify:
systemctl status airflow-log-cleanup.timer
systemctl list-timers

# Force-run сейчас:
sudo systemctl start airflow-log-cleanup.service
```

### 4.5 Logs

```bash
journalctl -u airflow-log-cleanup -n 50 --no-pager
journalctl -u airflow-log-cleanup -f   # tail in real-time
```

### 4.6 Cleanup после теста

```bash
sudo systemctl disable --now airflow-log-cleanup.timer
sudo rm /etc/systemd/system/airflow-log-cleanup.{service,timer}
sudo systemctl daemon-reload
```

---

## Step 5: Self-verification (5 min)

Запусти `verify.sh`:

```bash
bash verify.sh
```

Скрипт проверит:

- [x] cleanup.sh существует, executable, имеет shebang
- [x] `set -euo pipefail` присутствует
- [x] `trap` для cleanup есть
- [x] `--dry-run` поддерживается
- [x] shellcheck PASS (нет warnings)
- [x] Idempotency — повторный запуск не меняет state
- [x] Старые logs корректно gzipped
- [x] Новые logs не тронуты
- [x] systemd unit-файлы валидны (systemd-analyze verify)
- [x] bats тесты есть и проходят

Все [x] — capstone завершён!

---

## Hints (если стопоришься)

Смотри `hints.md` для подсказок без spoilers.

---

## What's next

После capstone:

1. **Расширь скрипт**: добавь metric submission в Prometheus pushgateway, retry с exponential backoff для S3, structured JSON logging.

2. **Portfolio**: положи в свой GitHub (отдельный repo `airflow-ops-tools`). Это showcase production-bash skills для интервью.

3. **Production**: если работаешь — предложи Tech lead применить аналогичный pattern для других maintenance jobs (postgres backups, certbot renewals).

4. **Next courses**: 
   - SQL Fundamentals (если ещё не).
   - Python Course (если бэкграунд weak).
   - Apache Airflow Course — продолжение от bash к full orchestration.

Поздравляю с завершением Linux for Junior DE! Ты прошёл от первой `ls` до production-grade bash deployment. Это **реальные** skills, которые применяются каждый день.
