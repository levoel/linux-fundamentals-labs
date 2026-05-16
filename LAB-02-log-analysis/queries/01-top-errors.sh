#!/usr/bin/env bash
# Q1: Топ-10 DAG-ов по числу ERROR-строк в логе.
#
# Ожидаемый вывод — ровно 10 строк, формат:
#    <count> dag_id=<dag_name>
# Отсортированы по убыванию count.
#
# Внимание: в regex для dag_id должны быть и цифры (например, `dim_users_scd2`).
# [a-z_]+ — отрежет "2" и даст неверный результат.

set -euo pipefail

LOG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/airflow-scheduler.log"

if [[ ! -f "$LOG" ]]; then
    echo "ERROR: $LOG not found — run setup.sh first" >&2
    exit 1
fi

# TODO (Q1): Напиши pipeline, который:
#   1. Читает $LOG
#   2. Фильтрует строки с " ERROR "
#   3. Извлекает подстроку 'dag_id=<name>'
#   4. Считает встречаемость каждого dag_id
#   5. Сортирует по убыванию count
#   6. Берёт top-10
#
# Подсказка по командам: grep, grep -oE, sort, uniq -c, head
# Полную solution смотри в hints.md (только если застрял).

echo "TODO: implement Q1 — see TODO block above"
exit 0
