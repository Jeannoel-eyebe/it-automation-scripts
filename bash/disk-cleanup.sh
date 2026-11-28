#!/usr/bin/env bash
# List or delete aged files in a directory a technician names.
# Dry-run unless --execute is set. Refuses roots and protected directories.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: disk-cleanup.sh --path DIR [--older-than-days N] [--execute] [--log FILE]

Lists files last modified more than N days ago (default 7). Nothing is
deleted unless --execute is set. A filesystem root, a home directory, and
protected system directories are refused.
EOF
}

log_line() {
  local level="$1"
  local message="$2"
  local log_file="${3:-}"
  local stamp
  stamp="$(date -u '+%Y-%m-%d %H:%M:%S')"
  printf '%s [%s] %s\n' "$stamp" "$level" "$message"
  if [[ -n "$log_file" ]]; then
    mkdir -p -- "$(dirname -- "$log_file")"
    printf '%s [%s] %s\n' "$stamp" "$level" "$message" >>"$log_file"
  fi
}

safe_cleanup_path() {
  local input="$1"
  if [[ ! -d "$input" ]]; then
    printf 'Cleanup path does not exist or is not a directory: %s\n' "$input" >&2
    return 1
  fi
  if [[ -L "$input" ]]; then
    printf 'Refusing to clean a symbolic link: %s\n' "$input" >&2
    return 1
  fi
  local resolved root home_resolved
  resolved="$(realpath -e -- "$input")"
  root="$(realpath -e -- /)"
  if [[ "$resolved" == "$root" ]]; then
    printf 'Refusing to clean a filesystem root (%s).\n' "$resolved" >&2
    return 1
  fi
  if [[ -n "${HOME:-}" && -d "$HOME" ]]; then
    home_resolved="$(realpath -e -- "$HOME")"
    if [[ "$resolved" == "$home_resolved" ]]; then
      printf 'Refusing to clean the home directory itself (%s).\n' "$resolved" >&2
      return 1
    fi
  fi
  local denied=(/etc /usr /bin /sbin /lib /lib64 /boot /home /root /var /sys /proc /dev /opt)
  local item item_resolved
  for item in "${denied[@]}"; do
    if [[ -d "$item" ]]; then
      item_resolved="$(realpath -e -- "$item")"
      if [[ "$resolved" == "$item_resolved" ]]; then
        printf 'Refusing to clean a protected directory (%s).\n' "$resolved" >&2
        return 1
      fi
    fi
  done
  printf '%s\n' "$resolved"
}

main() {
  local path_arg="" older_than_days="7" execute=0 log_file=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --path)
        if [[ $# -lt 2 || -z "${2:-}" ]]; then
          printf 'Missing value for --path.\n' >&2
          usage >&2
          exit 2
        fi
        path_arg="$2"
        shift 2
        ;;
      --older-than-days)
        if [[ $# -lt 2 || -z "${2:-}" ]]; then
          printf 'Missing value for --older-than-days.\n' >&2
          exit 2
        fi
        older_than_days="$2"
        shift 2
        ;;
      --execute)
        execute=1
        shift
        ;;
      --log)
        if [[ $# -lt 2 || -z "${2:-}" ]]; then
          printf 'Missing value for --log.\n' >&2
          exit 2
        fi
        log_file="$2"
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

  if [[ -z "$path_arg" ]]; then
    printf 'Missing required argument --path.\n' >&2
    usage >&2
    exit 2
  fi
  if ! [[ "$older_than_days" =~ ^[0-9]+$ ]] || (( older_than_days < 1 || older_than_days > 3650 )); then
    printf -- '--older-than-days must be an integer from 1 to 3650.\n' >&2
    exit 2
  fi

  local resolved
  if ! resolved="$(safe_cleanup_path "$path_arg")"; then
    exit 2
  fi

  local listing
  listing="$(mktemp)"
  # The path is expanded now so the trap still works after this function returns.
  # shellcheck disable=SC2064
  trap "rm -f -- $(printf '%q' "$listing")" EXIT
  find "$resolved" -xdev -type f -mtime "+${older_than_days}" -print0 >"$listing"

  local -a files=()
  local count=0 mode="DryRun"
  if [[ -s "$listing" ]]; then
    mapfile -d '' files <"$listing"
  fi

  local file
  for file in "${files[@]}"; do
    [[ -z "$file" ]] && continue
    count=$((count + 1))
    if (( execute == 1 )); then
      if rm -f -- "$file"; then
        log_line INFO "Deleted $file" "$log_file"
      else
        log_line WARN "Could not delete $file" "$log_file"
      fi
    else
      log_line INFO "DRY-RUN would delete $file" "$log_file"
    fi
  done

  if (( execute == 1 )); then
    mode="Executed"
  fi
  printf 'Mode=%s Candidates=%s Path=%s\n' "$mode" "$count" "$resolved"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
