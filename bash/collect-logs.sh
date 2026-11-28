#!/usr/bin/env bash
# Copy recent log files into a tar.gz named for a ticket.
# Dry-run unless --execute is set. Source files are copied, not moved.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: collect-logs.sh --ticket INC0012345 --source PATH [--source PATH]...
       [--output-dir DIR] [--max-files N] [--max-size-mb N] [--execute]

Ticket numbers look like INC0012345, REQ0001234, RITM0001234, or CHG0001234.
Matching extensions are log, txt, csv, evtx, and xml.
EOF
}

log_line() {
  local level="$1"
  local message="$2"
  printf '%s [%s] %s\n' "$(date -u '+%Y-%m-%d %H:%M:%S')" "$level" "$message"
}

main() {
  local ticket="" output_dir="output" max_files=50 max_size_mb=25 execute=0
  local -a sources=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --ticket)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --ticket.\n' >&2; exit 2; }
        ticket="$2"
        shift 2
        ;;
      --source)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --source.\n' >&2; exit 2; }
        sources+=("$2")
        shift 2
        ;;
      --output-dir)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --output-dir.\n' >&2; exit 2; }
        output_dir="$2"
        shift 2
        ;;
      --max-files)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --max-files.\n' >&2; exit 2; }
        max_files="$2"
        shift 2
        ;;
      --max-size-mb)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --max-size-mb.\n' >&2; exit 2; }
        max_size_mb="$2"
        shift 2
        ;;
      --execute)
        execute=1
        shift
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

  if ! [[ "$ticket" =~ ^(INC|REQ|RITM|CHG)[0-9]{6,10}$ ]]; then
    printf 'TicketNumber must look like INC0012345.\n' >&2
    exit 2
  fi
  if (( ${#sources[@]} == 0 || ${#sources[@]} > 20 )); then
    printf 'Provide 1 to 20 --source paths.\n' >&2
    exit 2
  fi
  if ! [[ "$max_files" =~ ^[0-9]+$ ]] || (( max_files < 1 || max_files > 500 )); then
    printf 'Max files must be from 1 to 500.\n' >&2
    exit 2
  fi
  if ! [[ "$max_size_mb" =~ ^[0-9]+$ ]] || (( max_size_mb < 1 || max_size_mb > 200 )); then
    printf 'Max file size must be from 1 to 200 MB.\n' >&2
    exit 2
  fi

  local max_bytes=$((max_size_mb * 1024 * 1024))
  local listing used_names
  listing="$(mktemp)"
  used_names="$(mktemp)"
  # The paths are expanded now so the trap still works after this function returns.
  # shellcheck disable=SC2064
  trap "rm -f -- $(printf '%q' "$listing") $(printf '%q' "$used_names")" EXIT

  local source file size ext mtime
  for source in "${sources[@]}"; do
    if [[ -L "$source" ]]; then
      printf 'Refusing to follow a symbolic link: %s\n' "$source" >&2
      exit 2
    fi
    if [[ ! -e "$source" ]]; then
      printf 'Source path not found: %s\n' "$source" >&2
      exit 2
    fi
    if [[ -f "$source" ]]; then
      printf '%s\0' "$source"
    else
      find "$source" -xdev -type f -print0
    fi
  done >"$listing" || true

  local -a ranked=()
  while IFS= read -r -d '' file; do
    [[ -z "$file" || -L "$file" ]] && continue
    ext="${file##*.}"
    ext="${ext,,}"
    case "$ext" in
      log|txt|csv|evtx|xml) ;;
      *) continue ;;
    esac
    size="$(stat -c '%s' -- "$file")"
    if (( size > max_bytes )); then
      log_line WARN "Skipping $file because it is larger than ${max_size_mb} MB."
      continue
    fi
    mtime="$(stat -c '%Y' -- "$file")"
    printf '%s\t%s\n' "$mtime" "$file"
  done <"$listing" | sort -nr | head -n "$max_files" >"${listing}.ranked" || true

  local count=0
  while IFS=$'\t' read -r _mtime file; do
    [[ -z "${file:-}" ]] && continue
    count=$((count + 1))
    ranked+=("$file")
    if (( execute == 0 )); then
      log_line INFO "DRY-RUN would collect $file for $ticket."
    fi
  done <"${listing}.ranked"
  rm -f -- "${listing}.ranked"

  if (( execute == 0 )); then
    printf 'Ticket %s matched %s file(s).\n' "$ticket" "$count"
    return 0
  fi
  if (( count == 0 )); then
    log_line WARN "No matching log files for $ticket."
    printf 'Ticket %s matched 0 file(s).\n' "$ticket"
    return 0
  fi

  local stamp destination archive leaf suffix target original
  stamp="$(date -u '+%Y%m%dT%H%M%SZ')"
  destination="${output_dir}/${ticket}-${stamp}"
  mkdir -p -- "$destination"
  for file in "${ranked[@]}"; do
    leaf="$(basename -- "$file")"
    suffix=1
    while grep -Fxq -- "$leaf" "$used_names"; do
      suffix=$((suffix + 1))
      original="$(basename -- "$file")"
      if [[ "$original" == *.* ]]; then
        leaf="${original%.*}_${suffix}.${original##*.}"
      else
        leaf="${original}_${suffix}"
      fi
    done
    printf '%s\n' "$leaf" >>"$used_names"
    target="${destination}/${leaf}"
    cp -p -- "$file" "$target"
    log_line INFO "Copied $file for $ticket."
  done
  archive="${destination}.tar.gz"
  tar -czf "$archive" -C "$destination" .
  log_line INFO "Collected $count files for $ticket into $archive."
  printf 'Ticket %s matched %s file(s). Archive=%s\n' "$ticket" "$count" "$archive"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
