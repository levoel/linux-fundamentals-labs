# LAB-03: rsync-Based Daily Reports Deploy Pipeline

**Время:** ~1.5 часа
**Сложность:** intermediate
**Что получишь:** production-grade bash-скрипт для синхронизации данных через `rsync` с ротацией бэкапов, dry-run режимом, checksum-верификацией.

## Сценарий

Каждое утро в 06:30 Airflow собирает дневные отчёты в `/tmp/daily-reports-source/2026-MM-DD/` — около 50 файлов: CSV-агрегаты, json metrics, log-файлы. Тимлид Игорь говорит:

> «Нам нужно гонять эти отчёты на backup-сервер. Не хочу слышать про Python — это синк файлов, тут bash + rsync. Условия:
>
> 1. Скрипт каждое утро отправляет сегодняшние отчёты на `backup`.
> 2. На backup-сервере храним только **последние 7 дней**. Старше — удалить.
> 3. Если transfer прервался (сеть мигнула) — **возобновляемся** с того же места.
> 4. После синка — **проверяем checksum**, что файлы не побились.
> 5. **Stats** в конце: сколько файлов, сколько байт передано, сколько удалено.
> 6. Должен быть **`--dry-run`** флаг — увидеть что будет, без реального действия.
> 7. **Идемпотентный**: 10 раз запустишь подряд за один день — backup один и тот же.
>
> Положи в Airflow, поставлю на крон 06:35 ежедневно.»

Локально мы симулируем remote-server директорией `/tmp/daily-reports-backup/`. На реальном проде там был бы `rsync -e ssh ... user@backup:/path/`. Логика та же.

## Подготовка

```bash
cd labs/LAB-03-rsync-deploy
bash setup.sh
```

Setup создаёт:
- `/tmp/daily-reports-source/` с 8 директориями (последние 8 дней): `2026-05-06/` ... `2026-05-13/`. В каждой — ~50 файлов разных типов (csv, json, log) разного размера.
- `/tmp/daily-reports-backup/` — пустая, имитирует remote.
- `~/.ssh/config` запись `Host backup-mock` (опционально — для realism).

Идемпотентный: запускай повторно — `source` пересоздаётся, `backup` остаётся (это нужно для теста ротации).

## Задача

Открой `skeleton/sync-reports.sh` — там pre-filled скелет с `# TODO`. Допиши недостающее. Reference solution — в `reference/sync-reports.sh` (открывай только если совсем застрял).

### Требования к скрипту

1. **CLI**: `sync-reports.sh [--dry-run] [--source DIR] [--backup DIR] [--retention DAYS] [--help]`
2. **Defaults**: `--source=/tmp/daily-reports-source`, `--backup=/tmp/daily-reports-backup`, `--retention=7`
3. **Bash strict mode**: `set -euo pipefail` + `IFS=$'\n\t'`
4. **Логирование**: всё через функцию `log()` с timestamp, level (INFO/WARN/ERROR), stdout+stderr корректно разделены
5. **Trap cleanup**: lock-файл `/tmp/sync-reports.lock` создаётся в начале, удаляется в trap EXIT — защищает от параллельных запусков
6. **Rsync вызов**: с флагами `-a -z --partial --info=stats2 --human-readable`
   - `-a` — archive (preserve permissions/times/symlinks)
   - `-z` — compress
   - `--partial` — keep partially-transferred files for resume
   - `--info=stats2` — печатать статистику
7. **Checksum verify**: после rsync — для каждого скопированного файла посчитать `sha256sum` на source и на backup, сравнить. Если хоть один файл не совпадает — exit 1.
8. **Retention**: удалить с backup директории старше `$RETENTION_DAYS`. Использовать `find -mtime` или просто парсить имя `YYYY-MM-DD`.
9. **Dry-run**: при `--dry-run` — rsync с `-n`, без удаления старых дней, выводить «would do».
10. **Stats output**: в конце — «files: N, bytes: M, deleted_days: K».
11. **Shellcheck clean**: `shellcheck sync-reports.sh` без warnings.

### Шаги

```bash
# 1. Setup mock data
bash setup.sh

# 2. Открой skeleton
cp skeleton/sync-reports.sh sync-reports.sh
$EDITOR sync-reports.sh   # или vim/nano/code

# 3. Допиши TODO. Пробуй на dry-run чаще:
bash sync-reports.sh --dry-run

# 4. Когда уверен — реальный запуск:
bash sync-reports.sh

# 5. Запусти повторно — должно быть идемпотентно (no-op rsync, no deletions)
bash sync-reports.sh

# 6. Проверь
bash verify.sh
```

## Чеклист

- [ ] `sync-reports.sh --help` показывает usage
- [ ] `sync-reports.sh --dry-run` ничего не меняет на диске
- [ ] После `sync-reports.sh` в `/tmp/daily-reports-backup/` есть ровно 7 директорий (последние 7 дней)
- [ ] `2026-05-06` удалена (старше 7 дней при текущей дате `2026-05-13`)
- [ ] Checksum верификация прошла
- [ ] Повторный запуск (2-й раз подряд) — идемпотентен (`stats: files: 0, bytes: 0, deleted_days: 0`)
- [ ] `shellcheck sync-reports.sh` — чистый
- [ ] `verify.sh` — все 8 проверок зелёные

## Подводные камни

- `rsync -a --delete` без аргумента — может удалить весь destination. Без `--delete` ничего не удаляется на той стороне.
- Trailing slash в `rsync src/ dst/` vs `rsync src dst/` — **критично разное**: первый копирует *содержимое*, второй создаёт `dst/src/`.
- `find /path -mtime +7` — старше 7 дней по mtime, но если поставил `touch` после копирования — mtime сбился. Лучше парсить имя директории `YYYY-MM-DD`.
- На macOS `sha256sum` нет — есть `shasum -a 256`. Скрипт должен работать на обеих. (Cross-platform helper в skeleton.)
- Lock-файл: используй `flock(1)` если есть (Linux), иначе fallback на `mkdir /tmp/foo.lock` (атомарный на любой FS).
- `set -e` + `local var=$(cmd)` — exit code теряется. Используй `local var; var=$(cmd)`.

## Дальше

Этот скрипт — реальный production-pattern. В LAB-04 (capstone) ты его свяжешь с cron, systemd-timer и логом в `journald`.
