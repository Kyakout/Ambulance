#!/usr/bin/env bash
set -euo pipefail

TARGET_URL="${1:-http://localhost:8080}"
TARGET_URL="${TARGET_URL%/}"

echo "=== Security & WAF Probe Suite against ${TARGET_URL} ==="
echo "(Run ONLY against your own deployment.)"
echo

probe() {
  local label="$1"
  shift
  local code
  code="$(curl -sS -o /dev/null -w "%{http_code}" "$@" || true)"
  [[ -z "$code" ]] && code="000"
  printf "%-42s -> HTTP %s\n" "$label" "$code"
}

echo "--- 1. Baseline Normal Requests ---"
probe "GET /" "${TARGET_URL}/"
probe "GET /api/beds" "${TARGET_URL}/api/beds"

echo
echo "--- 2. SQL Injection Probe ---"
probe "GET /?id=1' OR '1'='1" "${TARGET_URL}/?id=1%27%20OR%20%271%27=%271"

echo
echo "--- 3. XSS Probe ---"
probe "GET /?q=<script>alert(1)</script>" "${TARGET_URL}/?q=%3Cscript%3Ealert(1)%3C/script%3E"

echo
echo "--- 4. Path Traversal Probe ---"
probe "GET /../../etc/passwd" --path-as-is "${TARGET_URL}/../../etc/passwd"

echo
echo "--- 5. Malicious Scanner User-Agent ---"
probe "GET / (UA: sqlmap/1.7)" -A "sqlmap/1.7" "${TARGET_URL}/"

echo
echo "--- 6. AI Crawler User-Agent ---"
probe "GET / (UA: GPTBot)" -A "GPTBot" "${TARGET_URL}/"

echo
echo "--- 7. Restricted Path Probe ---"
probe "GET /admin" "${TARGET_URL}/admin"

echo
echo "--- 8. Rate-Limit Burst Test (20 rapid GET /api/beds) ---"
triggered_429=0
for i in $(seq 1 20); do
  code="$(curl -sS -o /dev/null -w "%{http_code}" "${TARGET_URL}/api/beds" || true)"
  [[ -z "$code" ]] && code="000"
  printf "Request %02d -> HTTP %s\n" "$i" "$code"
  if [[ "$code" == "429" && "$triggered_429" -eq 0 ]]; then
    echo "  >> Rate limit triggered (HTTP 429) at request #${i}"
    triggered_429=1
  fi
done

if [[ "$triggered_429" -eq 0 ]]; then
  echo "  >> No HTTP 429 observed (expected locally before Cloudflare rate limiting is enabled)."
fi

echo
echo "=== Probe suite finished ==="
