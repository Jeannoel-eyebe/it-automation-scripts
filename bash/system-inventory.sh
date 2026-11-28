#!/usr/bin/env bash
# Write one CSV row describing this Linux computer. Read-only.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: system-inventory.sh [--output FILE]

Prints a one-row inventory CSV. With --output, the same text is written
to that file. This script reads /proc and /etc/os-release and is meant
for Linux.
EOF
}

csv_field() {
  local value="$1"
  value="${value//\"/\"\"}"
  printf '"%s"' "$value"
}

main() {
  local output=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --output)
        if [[ $# -lt 2 || -z "${2:-}" ]]; then
          printf 'Missing value for --output.\n' >&2
          exit 2
        fi
        output="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        printf 'Unknown argument: %s\n' "$1" >&2
        usage >&2
        exit 2
        ;;
    esac
  done

  if [[ ! -r /proc/meminfo ]]; then
    printf 'system-inventory.sh reads /proc and is meant for Linux.\n' >&2
    exit 1
  fi

  local computer caption version arch processors memory_kb memory_mb ipv4 disks collected
  computer="$(hostname)"
  caption="Linux"
  if [[ -r /etc/os-release ]]; then
    caption="$(awk -F= '/^PRETTY_NAME=/{print substr($0, index($0, "=") + 1); exit}' /etc/os-release)"
    caption="${caption%\"}"
    caption="${caption#\"}"
  fi
  version="$(uname -r)"
  arch="$(uname -m)"
  processors="$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc)"
  memory_kb="$(awk '/^MemTotal:/{print $2; exit}' /proc/meminfo)"
  memory_mb=$((memory_kb / 1024))
  if command -v ip >/dev/null 2>&1; then
    ipv4="$(ip -4 -o addr show scope global 2>/dev/null | awk '{split($4, parts, "/"); printf "%s;", parts[1]}' | sed 's/;$//')"
  else
    ipv4=""
  fi
  disks="$(df -P -k | awk 'NR > 1 {free = $4 / 1048576; total = ($3 + $4) / 1048576; printf "%s=%.1fGB free/%.1fGB; ", $NF, free, total}')"
  disks="${disks%; }"
  collected="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

  local header row
  header="ComputerName,OsCaption,OsVersion,Architecture,LogicalProcessors,MemoryMB,DiskSummary,IPv4,CollectedAtUtc"
  row="$(csv_field "$computer"),$(csv_field "$caption"),$(csv_field "$version"),$(csv_field "$arch"),$(csv_field "$processors"),$(csv_field "$memory_mb"),$(csv_field "$disks"),$(csv_field "$ipv4"),$(csv_field "$collected")"
  printf '%s\n%s\n' "$header" "$row"
  if [[ -n "$output" ]]; then
    mkdir -p -- "$(dirname -- "$output")"
    printf '%s\n%s\n' "$header" "$row" >"$output"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
