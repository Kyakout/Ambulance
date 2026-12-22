#!/usr/bin/env bash
set -euo pipefail

TARGET_URL="${1:-http://localhost:8080}"
TARGET_URL="${TARGET_URL%/}"
COUNT="${2:-30}"

ENDPOINTS=("/health" "/api/beds" "/api/ambulances")

echo "Sending ${COUNT} safe spaced GET requests to ${TARGET_URL}..."

for ((i = 1; i <= COUNT; i++)); do
  idx=$(( (i - 1) % ${#ENDPOINTS[@]} ))
  path="${ENDPOINTS[$idx]}"

  result="$(curl -sS -o /dev/null -w "%{http_code} %{time_total}" "${TARGET_URL}${path}" || echo "000 0")"
  code="$(echo "$result" | awk '{print $1}')"
  time_sec="$(echo "$result" | awk '{print $2}')"
  latency_ms="$(awk -v t="$time_sec" 'BEGIN { printf "%.1f", t * 1000 }')"

  printf "[%02d/%02d] GET %-16s -> HTTP %s | %s ms\n" "$i" "$COUNT" "$path" "$code" "$latency_ms"

  if (( i < COUNT )); then
    sleep 0.25
  fi
done

echo "Completed ${COUNT} safe requests."
