#!/usr/bin/env bash
# csv-quickcount — quickly count data rows in a CSV (excluding header).
#
# Usage:
#   csv-quickcount <file.csv>
#   csv-quickcount <file.csv> --with-header   # include header in count
#
# Examples:
#   csv-quickcount users.csv
#   zcat archive.csv.gz | csv-quickcount /dev/stdin
#
set -euo pipefail

usage() {
    cat >&2 <<EOF
Usage: csv-quickcount <file.csv> [--with-header]

Counts data rows in a CSV file (excludes header line by default).
EOF
    exit 64
}

if [[ $# -lt 1 ]]; then
    usage
fi

FILE="$1"
WITH_HEADER="${2:-}"

if [[ ! -r "$FILE" && "$FILE" != "-" && "$FILE" != "/dev/stdin" ]]; then
    echo "error: cannot read file: $FILE" >&2
    exit 66
fi

# wc -l counts newlines; CSV without trailing newline can lose 1 row,
# so we use awk for robust counting.
TOTAL=$(awk 'END {print NR}' "$FILE")

if [[ "$WITH_HEADER" == "--with-header" ]]; then
    echo "$TOTAL"
else
    if [[ "$TOTAL" -eq 0 ]]; then
        echo 0
    else
        echo $((TOTAL - 1))
    fi
fi
