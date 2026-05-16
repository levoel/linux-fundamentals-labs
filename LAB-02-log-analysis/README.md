# LAB-02: Airflow Scheduler Log Analysis

**Время:** ~2 часа
**Сложность:** beginner / intermediate
**Что получишь:** опыт реального DE-сценария — разбор большого лога только через UNIX-инструменты (`grep`, `sed`, `awk`, `sort`, `uniq`, `jq`).

## Сценарий

Ты вышел стажёром в команду Data Platform. Утром тимлид Игорь пишет в Slack:

> «Привет. У нас Airflow scheduler ночью что-то делал странное — много ERROR. SRE дал лог за последний день (50k строк), погляди и ответь:
>
> 1. **Топ-10 DAG-ов** по количеству ошибок. У кого больше всех — туда копаем первым.
> 2. **Какие задачи** падали по таймауту (`duration > 30s`)?
> 3. **Час-за-часом** ошибки за день — был ли пик?
> 4. **Какие пользователи** (owner) — у их DAG-ов есть FAIL?
> 5. Соедини всё в один **JSON-репорт** и кинь в наш канал.
>
> На завтра нужно. Лог в `airflow-scheduler.log`. Не пиши Python, тебе всё равно надо учиться bash — на проде питон не везде.»

## Подготовка

```bash
cd labs/LAB-02-log-analysis
bash setup.sh
```

Скрипт сгенерирует `airflow-scheduler.log` — синтетический, но реалистичный лог Airflow scheduler-а на ~50,000 строк за сутки. Формат строк:

```
[2026-05-13 06:12:34,123] {scheduler.py:455} INFO  - DagRun started: dag_id=user_events_etl run_id=manual__2026-05-13T06:12:00 owner=alice
[2026-05-13 06:13:01,456] {taskinstance.py:1402} INFO  - Task finished: dag_id=user_events_etl task_id=extract duration=12.34s state=success
[2026-05-13 06:15:22,789] {scheduler.py:455} ERROR - DagFileProcessor (PID 12345) for /opt/airflow/dags/etl_orders.py exited with code 1 dag_id=orders_etl owner=bob
[2026-05-13 06:18:44,012] {taskinstance.py:1402} WARN  - Task finished: dag_id=billing_sync task_id=upload duration=45.67s state=failed
```

## Задания

Открой `queries/` — там 5 файлов-заготовок. Каждый — bash one-liner (или 2-3 строки). Внутри `# TODO:` — где допиши свой код. Запусти `bash queries/01-top-errors.sh` чтобы проверить.

### Q1: Топ-10 DAG-ов по числу ERROR

Файл: `queries/01-top-errors.sh`. Вывод — 10 строк, формат `<count> <dag_id>`, отсортированы по убыванию count.

Подсказка: `grep ERROR` -> достать `dag_id=...` -> отсортировать -> посчитать через `uniq -c`.

### Q2: Задачи с timeout > 30s

Файл: `queries/02-slow-tasks.sh`. Вывести строки в формате `<duration>s <dag_id>/<task_id>`, отсортированы по убыванию duration. Брать только `state=failed` или строки со словом `timeout`.

### Q3: Распределение ошибок по часам

Файл: `queries/03-errors-by-hour.sh`. Формат: `<HH> <count>` (24 строки максимум, по часам 00–23). Только строки с ERROR.

### Q4: Уникальные owner-ы у которых DAG-и FAIL

Файл: `queries/04-failed-owners.sh`. Вывод — уникальные `owner=<name>` для строк со словами `failed`, `ERROR`, `exited with code`. Один owner — одна строка.

### Q5: Собрать JSON-репорт

Файл: `queries/05-json-report.sh`. Используй `jq -n` и переменные из предыдущих запросов, чтобы собрать:

```json
{
  "generated_at": "2026-05-13T12:00:00Z",
  "total_lines": 50000,
  "total_errors": 1234,
  "top_dags_by_errors": [
    {"dag_id": "orders_etl", "error_count": 156},
    ...
  ],
  "slow_tasks_count": 42,
  "unique_failed_owners": ["alice", "bob", "carol"]
}
```

## Запустить все проверки

```bash
bash verify.sh
```

Скрипт прогоняет каждый из 5 запросов и сравнивает вывод с `expected.md`. Должно быть 5/5 PASS.

## Чеклист

- [ ] `setup.sh` отработал, лог сгенерирован (`wc -l airflow-scheduler.log` ~= 50000)
- [ ] Q1: топ-10 DAG-ов по ERROR — правильный
- [ ] Q2: задачи с duration > 30s — правильный
- [ ] Q3: ошибки по часам — правильный
- [ ] Q4: уникальные failed owners — правильный
- [ ] Q5: JSON репорт валиден (`jq . report.json` без ошибок) и содержит все ключи
- [ ] `verify.sh` — все 5 проверок прошли

## Подсказки

Если совсем застрял — `cat hints.md`. Но сначала попробуй сам. Цель лабы — научиться строить пайплайны из `grep | awk | sort | uniq -c | sort -rn | head`. Это базовый язык DE для разбора любых логов (Airflow, k8s, Spark, Kafka, nginx, postgres).

## Подводные камни

- `grep -E` (extended regex) vs `grep` (basic) — следи за экранированием `()`, `+`, `?`.
- `awk -F=` vs `awk -F' '` — поле-сепаратор меняет логику.
- `sort | uniq -c` — `uniq` работает только на **отсортированном** входе.
- `sort -rn` vs `sort -r` — `n` для numeric, иначе `10 > 9` будет false (лексикографически).
- На macOS BSD-awk и BSD-sed; GNU-only флаги (`sed -i ''` vs `sed -i`) могут не работать. Лаба тестировалась на обеих.
- `jq -n` (null input) + `--arg`, `--argjson` — для сборки JSON из переменных.
