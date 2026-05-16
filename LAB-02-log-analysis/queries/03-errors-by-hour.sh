#!/usr/bin/env bash
# Q3: Распределение ERROR по часам суток.
#
# Ожидаемый вывод: для каждого часа (00..23) — одна строка
#    <HH> <count>
# Часы — в порядке возрастания (00 первой, 23 последней).
#
# Timestamp в логе: [2026-05-13 14:23:45,789]
# Час — символы 1..2 (после пробела между датой и временем) — substr($2, 1, 2)

set -euo pipefail

LOG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/airflow-scheduler.log"

if [[ ! -f "$LOG" ]]; then
    echo "ERROR: $LOG not found — run setup.sh first" >&2
    exit 1
fi

# TODO (Q3): Pipeline:
#   1. Фильтруй ERROR-строки
#   2. Извлеки час (2 символа после первого пробела в timestamp)
#   3. uniq -c (нужна sort перед этим)
#   4. Выведи в формате "<HH> <count>"
#
# Hint: awk '{print substr($2, 1, 2)}' даёт час.
# sort | uniq -c даёт "  count HH", переверни порядок awk-ом.

echo "TODO: implement Q3"
exit 0
