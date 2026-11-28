#!/usr/bin/env bash
# DNS, ping, and a short TCP check. Read-only. At most 100 hosts and 10 ports.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: network-troubleshoot.sh (--host NAME | --hosts-file FILE) [--port N]...
       [--timeout SECONDS] [--output FILE]

Checks name resolution, one ping, and the TCP ports you name (default
443, 445, and 3389). This is a connectivity check, not a scanner.
EOF
}

connectivity_diagnosis() {
  local dns_ok="$1"
  local ping_ok="$2"
  local open_count="$3"
  local closed_count="$4"
  if (( dns_ok == 0 )); then
    printf '%s\n' "The name does not resolve. Verify the hostname, the DNS suffix, and which DNS server the workstation is using."
    return 0
  fi
  if (( open_count == 0 && closed_count == 0 )); then
    if (( ping_ok == 1 )); then
      printf '%s\n' "The name resolves and the host answers ping. No TCP ports were requested."
    else
      printf '%s\n' "The name resolves, but ping failed. No TCP ports were requested, so check power, VLAN, and whether ICMP is blocked."
    fi
    return 0
  fi
  if (( ping_ok == 1 && open_count > 0 )); then
    printf '%s\n' "Basic connectivity looks healthy for the ports that opened."
    return 0
  fi
  if (( ping_ok == 1 && open_count == 0 )); then
    printf '%s\n' "The host answers ping, but every checked port is closed. Confirm the service is running and that a host firewall allows the port."
    return 0
  fi
  if (( ping_ok == 0 && open_count > 0 )); then
    printf '%s\n' "The name resolves and at least one service port is open, but ping failed. ICMP is often blocked; treat the open port as the stronger signal."
    return 0
  fi
  printf '%s\n' "The name resolves, but ping failed and every checked port is closed. Check that the host is powered on, on the right VLAN, and not blocked by a firewall."
}

valid_host() {
  local host="$1"
  [[ "$host" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,252}[A-Za-z0-9])?$ ]]
}

csv_field() {
  local value="$1"
  value="${value//\"/\"\"}"
  printf '"%s"' "$value"
}

main() {
  local -a hosts=() ports=()
  local hosts_file="" timeout="2" output=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --host)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --host.\n' >&2; exit 2; }
        hosts+=("$2")
        shift 2
        ;;
      --hosts-file)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --hosts-file.\n' >&2; exit 2; }
        hosts_file="$2"
        shift 2
        ;;
      --port)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --port.\n' >&2; exit 2; }
        ports+=("$2")
        shift 2
        ;;
      --timeout)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --timeout.\n' >&2; exit 2; }
        timeout="$2"
        shift 2
        ;;
      --output)
        [[ $# -ge 2 && -n "${2:-}" ]] || { printf 'Missing value for --output.\n' >&2; exit 2; }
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

  if [[ -n "$hosts_file" ]]; then
    [[ -f "$hosts_file" ]] || { printf 'Hosts file not found: %s\n' "$hosts_file" >&2; exit 2; }
    local line_number=0 line
    while IFS= read -r line || [[ -n "$line" ]]; do
      line_number=$((line_number + 1))
      line="${line#"${line%%[![:space:]]*}"}"
      line="${line%"${line##*[![:space:]]}"}"
      [[ -z "$line" || "$line" == \#* ]] && continue
      if [[ "$line" == *" "* || "$line" == *$'\t'* ]]; then
        printf 'Hosts file line %s must contain one host and no spaces: %s\n' "$line_number" "$line" >&2
        exit 2
      fi
      hosts+=("$line")
    done <"$hosts_file"
  fi

  if (( ${#hosts[@]} == 0 )); then
    printf 'Provide --host or --hosts-file.\n' >&2
    usage >&2
    exit 2
  fi
  if (( ${#hosts[@]} > 100 )); then
    printf 'Too many hosts (%s). The limit is 100.\n' "${#hosts[@]}" >&2
    exit 2
  fi
  if (( ${#ports[@]} == 0 )); then
    ports=(443 445 3389)
  fi
  if (( ${#ports[@]} > 10 )); then
    printf 'Too many ports. The limit is 10.\n' >&2
    exit 2
  fi
  if ! [[ "$timeout" =~ ^[0-9]+$ ]] || (( timeout < 1 || timeout > 15 )); then
    printf 'Timeout must be an integer from 1 to 15.\n' >&2
    exit 2
  fi

  local port
  for port in "${ports[@]}"; do
    if ! [[ "$port" =~ ^[0-9]+$ ]] || (( port < 1 || port > 65535 )); then
      printf 'Port %s is outside 1-65535.\n' "$port" >&2
      exit 2
    fi
  done

  local report
  report="$(mktemp)"
  # The path is expanded now so the trap still works after this function returns.
  # shellcheck disable=SC2064
  trap "rm -f -- $(printf '%q' "$report")" EXIT
  printf '%s\n' "ComputerName,DnsOk,Addresses,PingOk,Ports,Diagnosis" >"$report"

  local host dns_ok ping_ok addresses open_count closed_count port_summary diagnosis
  for host in "${hosts[@]}"; do
    if ! valid_host "$host"; then
      printf 'Invalid host: %s\n' "$host" >&2
      exit 2
    fi
    dns_ok=0
    ping_ok=0
    addresses=""
    open_count=0
    closed_count=0
    port_summary=""
    if getent ahostsv4 "$host" >/dev/null 2>&1 || [[ "$host" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      dns_ok=1
      addresses="$(getent ahostsv4 "$host" | awk '{print $1}' | awk '!seen[$0]++' | paste -sd ';' -)"
      if ping -c 1 -W "$timeout" "$host" >/dev/null 2>&1; then
        ping_ok=1
      fi
      for port in "${ports[@]}"; do
        # The inner shell must expand its own arguments for /dev/tcp.
        # shellcheck disable=SC2016
        if timeout "$timeout" bash -c 'echo >/dev/tcp/"$1"/"$2"' _ "$host" "$port" >/dev/null 2>&1; then
          open_count=$((open_count + 1))
          port_summary+="${port}=open;"
        else
          closed_count=$((closed_count + 1))
          port_summary+="${port}=closed;"
        fi
      done
      port_summary="${port_summary%;}"
    fi
    diagnosis="$(connectivity_diagnosis "$dns_ok" "$ping_ok" "$open_count" "$closed_count")"
    printf '%s,%s,%s,%s,%s,%s\n' \
      "$(csv_field "$host")" \
      "$(csv_field "$dns_ok")" \
      "$(csv_field "$addresses")" \
      "$(csv_field "$ping_ok")" \
      "$(csv_field "$port_summary")" \
      "$(csv_field "$diagnosis")" >>"$report"
    printf '%s: %s\n' "$host" "$diagnosis"
  done

  cat "$report"
  if [[ -n "$output" ]]; then
    mkdir -p -- "$(dirname -- "$output")"
    cp -- "$report" "$output"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
