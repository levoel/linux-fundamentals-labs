# LAB-02 hints

Подсказки идут от *самой лёгкой* (тип команды) до *полного решения*. Открой только нужную и закрой остальные.

## Q1: Top-10 DAGs by ERROR

**Лёгкая:** grep + grep -oE + sort + uniq -c + sort -rn + head

**Средняя:**
```bash
grep ERROR LOG | grep -oE 'dag_id=[a-z0-9_]+' | sort | uniq -c | sort -rn | head -10
```

**Полная:**
```bash
LOG=airflow-scheduler.log
grep ' ERROR ' "$LOG" \
  | grep -oE 'dag_id=[a-z0-9_]+' \
  | sort \
  | uniq -c \
  | sort -rn \
  | head -10
```

Капкан: `grep -oE 'dag_id=[a-z_]+'` (без цифр) обрежет `dim_users_scd2` до `dim_users_scd`.

---

## Q2: Slow tasks (duration > 30s)

**Лёгкая:** awk с -F разделителем по `=` и пробелу. Извлекаешь поля `duration`, `dag_id`, `task_id`.

**Средняя:**
```bash
awk -F'[= ]' '...'
```
В awk: пройдись по полям, если `$i == "duration"` — следующее поле есть число с `s` на конце. Преобразуй через `gsub(/s$/, "", dur)` и сравни `dur+0 > 30`.

**Полная:**
```bash
LOG=airflow-scheduler.log
grep -E 'duration=[0-9]+\.[0-9]+s' "$LOG" \
  | awk -F'[= ]' '{
      for (i=1; i<=NF; i++) {
          if ($i == "duration") dur=$(i+1)
          if ($i == "dag_id")   dag=$(i+1)
          if ($i == "task_id")  task=$(i+1)
      }
      gsub(/s$/, "", dur)
      if (dur+0 > 30) printf "%ss %s/%s\n", dur, dag, task
  }' \
  | sort -rn \
  | head -20
```

---

## Q3: Errors by hour

**Лёгкая:** для каждой ERROR-строки бери `substr($2, 1, 2)` — это первые 2 символа второго whitespace-разделённого поля, т.е. час из `14:23:45,789`.

**Средняя:**
```bash
grep ERROR LOG | awk '{print substr($2, 1, 2)}' | sort | uniq -c
```

**Полная:** (привести вывод к виду `HH count`):
```bash
LOG=airflow-scheduler.log
grep ' ERROR ' "$LOG" \
  | awk '{print substr($2, 1, 2)}' \
  | sort \
  | uniq -c \
  | awk '{printf "%s %d\n", $2, $1}'
```

---

## Q4: Unique failed owners

**Полная:**
```bash
LOG=airflow-scheduler.log
grep -E 'state=failed|ERROR|exited with code' "$LOG" \
  | grep -oE 'owner=[a-z]+' \
  | sort -u
```

`sort -u` = `sort | uniq` (на один процесс меньше).

---

## Q5: JSON report

Самое сложное, потому что объединяет всё.

**Полная (один из вариантов):**
```bash
LOG=airflow-scheduler.log
OUT=report.json

total_lines=$(wc -l < "$LOG" | tr -d ' ')
total_errors=$(grep -c ' ERROR ' "$LOG")
slow_count=$(grep -oE 'duration=[0-9]+\.[0-9]+' "$LOG" \
    | awk -F= '{if ($2+0 > 30) c++} END {print c+0}')

# top_dags: один объект на строку, потом jq -s собирает в массив
top_dags_json=$(
  grep ' ERROR ' "$LOG" \
    | grep -oE 'dag_id=[a-z0-9_]+' \
    | sed 's/^dag_id=//' \
    | sort | uniq -c | sort -rn | head -10 \
    | awk '{printf "{\"dag_id\": \"%s\", \"error_count\": %d}\n", $2, $1}' \
    | jq -s .
)

owners_json=$(
  grep -E 'state=failed|ERROR|exited with code' "$LOG" \
    | grep -oE 'owner=[a-z]+' \
    | sed 's/^owner=//' \
    | sort -u \
    | jq -R . | jq -s .
)

jq -n \
  --arg generated_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --argjson total_lines  "$total_lines"  \
  --argjson total_errors "$total_errors" \
  --argjson top_dags     "$top_dags_json" \
  --argjson slow_count   "$slow_count"  \
  --argjson owners       "$owners_json" \
  '{
    generated_at: $generated_at,
    total_lines: $total_lines,
    total_errors: $total_errors,
    top_dags_by_errors: $top_dags,
    slow_tasks_count: $slow_count,
    unique_failed_owners: $owners
  }' | tee "$OUT"
```

Идея:
- `--arg X val` — передать `val` как строку.
- `--argjson X val` — передать `val` как уже-готовый JSON (число, массив, объект).
- `jq -R . | jq -s .` — каждая строка stdin -> JSON-строка -> массив.
