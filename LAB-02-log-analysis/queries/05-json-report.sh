#!/usr/bin/env bash
# Q5: Собрать JSON-репорт на основе результатов Q1..Q4.
#
# Вывод (на stdout): валидный JSON со структурой:
#   {
#     "generated_at": "<ISO-8601 timestamp>",
#     "total_lines": <int>,
#     "total_errors": <int>,
#     "top_dags_by_errors": [
#       {"dag_id": "orders_etl", "error_count": 2123},
#       ...
#       (10 элементов)
#     ],
#     "slow_tasks_count": <int>,
#     "unique_failed_owners": ["alice", "bob", ...]
#   }
#
# Записать также в файл report.json (в директории лабы).
#
# Подсказка: используй `jq -n` (null input) с --arg / --argjson, чтобы вкладывать
# bash-переменные в JSON. Для массивов — `jq -R . | jq -s .` или `jq -Rn '[inputs]'`.

set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG="$LAB_DIR/airflow-scheduler.log"
OUT="$LAB_DIR/report.json"

if [[ ! -f "$LOG" ]]; then
    echo "ERROR: $LOG not found — run setup.sh first" >&2
    exit 1
fi

# TODO (Q5):
#   1. Вычисли total_lines (wc -l)
#   2. Вычисли total_errors (grep -c ERROR)
#   3. Собери top_dags_by_errors как JSON массив объектов (jq может)
#   4. Вычисли slow_tasks_count (как в Q2)
#   5. Собери unique_failed_owners как JSON массив строк (как в Q4)
#   6. Скомпонуй финальный JSON через `jq -n --argjson ... --arg ...`
#   7. Запиши в $OUT и продублируй в stdout

echo "TODO: implement Q5 — build JSON report"
exit 0
