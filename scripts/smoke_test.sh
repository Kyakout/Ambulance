#!/usr/bin/env bash
set -euo pipefail

TARGET_URL="${1:-http://localhost:8080}"
TARGET_URL="${TARGET_URL%/}"

FAILED=0
TMP_BODY="$(mktemp)"
trap 'rm -f "$TMP_BODY"' EXIT

echo "Running smoke tests against: ${TARGET_URL}"

# 1. GET /health -> HTTP 200 and contains "healthy"
HEALTH_CODE="$(curl -sS -o "$TMP_BODY" -w "%{http_code}" "${TARGET_URL}/health" || echo "000")"
HEALTH_BODY="$(cat "$TMP_BODY")"
if [[ "$HEALTH_CODE" == "200" && "$HEALTH_BODY" == *'"healthy"'* ]]; then
  echo "[PASS] GET /health -> HTTP ${HEALTH_CODE} (${HEALTH_BODY})"
else
  echo "[FAIL] GET /health -> HTTP ${HEALTH_CODE} (${HEALTH_BODY})"
  FAILED=1
fi

# 2. GET /api/beds -> HTTP 200 and contains hospital data
BEDS_CODE="$(curl -sS -o "$TMP_BODY" -w "%{http_code}" "${TARGET_URL}/api/beds" || echo "000")"
BEDS_BODY="$(cat "$TMP_BODY")"
if [[ "$BEDS_CODE" == "200" && "$BEDS_BODY" == *'"hospitals"'* && "$BEDS_BODY" == *'"icu_beds_available"'* ]]; then
  echo "[PASS] GET /api/beds -> HTTP ${BEDS_CODE} (hospital records found)"
else
  echo "[FAIL] GET /api/beds -> HTTP ${BEDS_CODE} (${BEDS_BODY})"
  FAILED=1
fi

# 3. GET /api/ambulances -> HTTP 200
AMB_CODE="$(curl -sS -o "$TMP_BODY" -w "%{http_code}" "${TARGET_URL}/api/ambulances" || echo "000")"
AMB_BODY="$(cat "$TMP_BODY")"
if [[ "$AMB_CODE" == "200" && "$AMB_BODY" == *'"ambulances"'* ]]; then
  echo "[PASS] GET /api/ambulances -> HTTP ${AMB_CODE} (ambulance records found)"
else
  echo "[FAIL] GET /api/ambulances -> HTTP ${AMB_CODE} (${AMB_BODY})"
  FAILED=1
fi

if [[ "$FAILED" -ne 0 ]]; then
  echo "Smoke test suite FAILED."
  exit 1
fi

echo "Smoke test suite PASSED."
exit 0
