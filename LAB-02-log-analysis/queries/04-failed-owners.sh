#!/usr/bin/env bash
# Q4: Уникальные owner-ы, у которых хоть один FAIL.
#
# Ожидаемый вывод: одна строка на owner, формат
#    owner=<name>
# Отсортировано по алфавиту, без дубликатов.
#
# "FAIL" = строка содержит одно из:
#   - " ERROR "
#   - "state=failed"
#   - "exited with code"

set -euo pipefail

LOG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/airflow-scheduler.log"

if [[ ! -f "$LOG" ]]; then
    echo "ERROR: $LOG not found — run setup.sh first" >&2
    exit 1
fi

# TODO (Q4): Pipeline:
#   1. Фильтруй FAIL-строки (grep -E с alternation)
#   2. Извлеки owner=<name>
#   3. sort -u (uniq + sort)
#
# Hint: grep -E 'pattern1|pattern2|pattern3'

echo "TODO: implement Q4"
exit 0
