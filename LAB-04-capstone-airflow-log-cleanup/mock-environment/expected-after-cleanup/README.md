# Expected state after cleanup

После корректного запуска `cleanup.sh` на mock environment должно быть следующее.

## Files counts

- **Старые .log файлы (>7 дней)**: должны исчезнуть (или стать .gz). Было ~50.
- **Новые .log файлы (<7 дней)**: должны остаться неизменными. Было ~30.
- **Уже сжатые .log.gz**: должны остаться нетронутыми. Было 5.
- **Файл с пробелами**: если ему было >7 дней — должен стать .gz.

## Total counts before/after

| Status | Before | After |
|--------|--------|-------|
| Total files | ~86 | ~86 (но больше .gz) |
| .log (any age) | ~81 | ~30 (только новые) |
| .gz | 5 | ~56 (5 старые + 50+ свежесжатые + 1 с пробелами) |
| New .log (<7d) | 30 | 30 (нетронуты) |

## Total size

После cleanup общий размер директории должен быть меньше (gzip ~10x compression на текстах).

## Verification commands

```bash
# Сколько .log осталось?
find /tmp/mock-airflow-logs -name '*.log' -not -name '*.gz' | wc -l
# Expected: ~30 (только новые)

# Сколько .gz?
find /tmp/mock-airflow-logs -name '*.log.gz' | wc -l
# Expected: ~56

# Проверь idempotency:
./cleanup.sh --log-dir /tmp/mock-airflow-logs
# Output должен показать: "Found 0 candidate files"

# Проверь что новые logs не тронуты:
find /tmp/mock-airflow-logs -name '*recent*' | head -5
# Должны быть с .log (не .gz)
```

## Что если не совпало

- Если **новые .log** стали .gz — find filter неправильный (`-mtime +7` vs `-mtime 7` vs `-mtime -7`).
- Если **.log.gz** были тронуты — забыл `-not -name '*.gz'`.
- Если **файл с пробелами** пропущен — find или iteration не NULL-safe.
- Если **idempotency** ломается — повторный запуск что-то делает — посмотри логи, что найдено.

Verify через `bash verify.sh` для автоматической проверки всех условий.
