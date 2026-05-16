# Expected output for LAB-02

Лог детерминированный (seed=42 в `setup.sh`). Если ты переcгенерировал лог тем же setup-скриптом — числа ниже должны совпасть до последней цифры.

## Sanity

```
total lines in log : 50000
total ERROR lines  : 13757
```

## Q1: Top-10 DAGs by ERROR

```
2123 dag_id=orders_etl
1828 dag_id=warehouse_refresh
1794 dag_id=billing_sync
1486 dag_id=ml_features
1314 dag_id=kafka_to_s3
1141 dag_id=fct_payments
1072 dag_id=dim_users_scd2
 913 dag_id=session_aggregator
 733 dag_id=user_events_etl
 604 dag_id=vendor_api_pull
```

Note: `uniq -c` форматирует count с правым выравниванием в 8 символов — пробелы перед числом нормальны.

## Q2: Slow tasks (duration > 30s) — top 20 by duration desc

Точный набор зависит от чисел после запятой. **Главное:**
- общее количество медленных задач: **2906**
- top-1 по длительности — около `179.99s` (логика setup-а: durations в WARN-line uniform в [30, 180), пик ~ 180).
- все 12 DAG-ов встречаются среди медленных.

Точный top-3 (для seed=42):

```
179.99s fct_payments/transform
179.90s user_events_etl/extract
179.86s user_events_etl/load
```

`verify.sh` проверяет именно **count** (2906) и присутствие топ-3.

## Q3: Errors by hour

```
00 338
01 384
02 956
03 1682
04 1354
05 726
06 340
07 364
08 355
09 345
10 352
11 344
12 306
13 378
14 1509
15 1216
16 388
17 365
18 361
19 341
20 333
21 335
22 338
23 347
```

Виден ночной пик в 03:00 (≈ 1682) и дневной в 14:00 (≈ 1509). Это нужно объяснить тимлиду.

## Q4: Unique failed owners

```
owner=alice
owner=bob
owner=carol
owner=dave
owner=erin
owner=frank
```

Все 6 owner-ов имеют хоть один FAIL — это нормально при 13.7k ошибок и распределении DAG-ов между ними.

## Q5: JSON report shape

`report.json` должен валидно парситься `jq` и содержать **ровно эти ключи**:

```
.generated_at         # ISO-8601 string
.total_lines          # 50000
.total_errors         # 13757
.top_dags_by_errors   # array, length 10
.slow_tasks_count     # 2906
.unique_failed_owners # array, length 6
```

Каждый элемент `top_dags_by_errors` — объект:

```json
{"dag_id": "orders_etl", "error_count": 2123}
```

`verify.sh` использует `jq` для проверки структуры и значений.
