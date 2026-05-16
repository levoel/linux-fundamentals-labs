#!/usr/bin/env bash
# Q2: Задачи с duration > 30 секунд.
#
# Ожидаемый вывод: для каждой такой задачи одна строка вида
#    <duration>s <dag_id>/<task_id>
# Отсортированы по убыванию duration. Выведи top-20 — самые медленные.
#
# Поля в логе выглядят так:
#   duration=45.67s
#   dag_id=billing_sync
#   task_id=upload
#
# Подсказка: используй awk c -F'[= ]' и проверяй имена полей,
# или grep -oE и считай вручную.

set -euo pipefail

LOG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/airflow-scheduler.log"

if [[ ! -f "$LOG" ]]; then
    echo "ERROR: $LOG not found — run setup.sh first" >&2
    exit 1
fi

# TODO (Q2): Напиши pipeline:
#   1. Фильтруй строки, где есть duration=... (это WARN/INFO с Task finished)
#   2. Извлеки duration, dag_id, task_id
#   3. Оставь только те, где duration > 30
#   4. Выведи в формате "<duration>s <dag_id>/<task_id>"
#   5. Сортируй по убыванию (numeric)
#   6. Top-20
#
# Hint: awk поддерживает арифметику. `awk '{... if (dur+0 > 30) ...}'`.

echo "TODO: implement Q2"
exit 0
