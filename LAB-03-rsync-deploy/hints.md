# LAB-03 hints

Подсказки идут от мягких к жёстким. Открывай только нужное.

## TODO 1: strict mode

```bash
set -euo pipefail
IFS=$'\n\t'
```

- `-e` — выход при первой ошибке
- `-u` — нет необъявленных переменных
- `-o pipefail` — в pipeline `cmd1 | cmd2`, если cmd1 fail, весь pipe fail
- `IFS=$'\n\t'` — word splitting только по newline и tab, не по space (защита от пробелов в путях)

## TODO 2: log() roting

```bash
log() {
    local level="$1"; shift
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    if [[ "$level" == "ERROR" ]]; then
        printf '[%s] %s: %s\n' "$ts" "$level" "$*" >&2
    else
        printf '[%s] %s: %s\n' "$ts" "$level" "$*"
    fi
}
```

## TODO 3: CLI parsing

Уже сделано в skeleton — `while/case`. Альтернатива: `getopt` (GNU) или `getopts` (POSIX, только short flags).

## TODO 4: sha256_of cross-platform

```bash
sha256_of() {
    local f="$1"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$f" | awk '{print $1}'
    else
        shasum -a 256 "$f" | awk '{print $1}'
    fi
}
```

## TODO 5: lockfile

Уже сделано через `mkdir` (атомарный). Можно лучше через `flock -n`:

```bash
exec 9>"$LOCKFILE"
if ! flock -n 9; then
    log ERROR "another instance running"
    exit 75
fi
```

## TODO 6: rsync call + stats parsing

```bash
do_rsync() {
    local extra=()
    [[ $DRY_RUN -eq 1 ]] && extra+=("-n")

    local out
    out=$(rsync -a -z --partial --info=stats2 --human-readable "${extra[@]}" \
        "$SOURCE_DIR/" "$BACKUP_DIR/")

    STAT_FILES_TRANSFERRED=$(printf '%s\n' "$out" \
        | awk -F': ' '/Number of regular files transferred/ {gsub(",", "", $2); print $2+0}')
    STAT_BYTES_TRANSFERRED=$(printf '%s\n' "$out" \
        | awk -F': ' '/Total transferred file size/ {print $2}' | head -n1)

    [[ -z "$STAT_FILES_TRANSFERRED" ]] && STAT_FILES_TRANSFERRED=0

    printf '%s\n' "$out" | sed 's/^/    /'
}
```

**Trailing slash важен**: `"$SOURCE_DIR/"` (со слешем) — содержимое source копируется в backup. Без слеша — создаётся `backup/source/`.

## TODO 7: checksum verification

```bash
verify_checksums() {
    [[ $DRY_RUN -eq 1 ]] && { log INFO "(dry-run) skipping checksum"; return 0; }

    local mismatches=0 checked=0
    while IFS= read -r -d '' src; do
        local rel dst
        rel="${src#"$SOURCE_DIR"/}"
        dst="$BACKUP_DIR/$rel"
        if [[ ! -f "$dst" ]]; then
            log ERROR "missing on backup: $rel"
            mismatches=$((mismatches+1))
            continue
        fi
        if [[ "$(sha256_of "$src")" != "$(sha256_of "$dst")" ]]; then
            log ERROR "checksum mismatch: $rel"
            mismatches=$((mismatches+1))
        fi
        checked=$((checked+1))
    done < <(find "$SOURCE_DIR" -type f -print0)

    log INFO "checked=$checked mismatches=$mismatches"
    [[ $mismatches -eq 0 ]] || exit 1
}
```

Идиома `while read -d ''` + `find -print0` — единственный безопасный способ итерации по файлам, имена которых могут содержать пробелы/переносы.

## TODO 8: retention

Идея: имя директории — это уже дата в формате YYYY-MM-DD. Bash сравнивает строки лексикографически, и для ISO-format-даты это совпадает с хронологическим порядком.

```bash
prune_old_backups() {
    local cutoff
    if date -v-1d +%Y-%m-%d >/dev/null 2>&1; then
        cutoff=$(date -v-"${RETENTION_DAYS}"d +%Y-%m-%d)
    else
        cutoff=$(date -d "today -${RETENTION_DAYS} days" +%Y-%m-%d)
    fi

    local deleted=0
    while IFS= read -r dir; do
        local name
        name="$(basename "$dir")"
        [[ "$name" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue
        if [[ "$name" < "$cutoff" ]]; then
            if [[ $DRY_RUN -eq 1 ]]; then
                log INFO "(dry-run) would delete: $dir"
            else
                log INFO "deleting old backup: $dir"
                rm -rf "$dir"
            fi
            deleted=$((deleted+1))
        fi
    done < <(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -type d | sort)

    STAT_DAYS_DELETED=$deleted
}
```

## Полное решение

Смотри `reference/sync-reports.sh`. Используй только если уже всё сделал и хочешь сравнить с эталоном.
