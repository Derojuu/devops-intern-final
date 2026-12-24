#!/usr/bin/env bash
set -euo pipefail

TARGET_URL="${1:-http://localhost:8080}"

if ! command -v curl >/dev/null 2>&1; then
  echo "ERROR: curl is required but not installed." >&2
  exit 2
fi

http_code=""
if ! http_code="$(curl --silent --show-error --output /dev/null --write-out "%{http_code}" --max-time 5 "${TARGET_URL}")"; then
  echo "FAIL: Request to ${TARGET_URL} failed (connection error or timeout)." >&2
  exit 1
fi

if [ "${http_code}" -eq 200 ]; then
  echo "OK: ${TARGET_URL} returned HTTP ${http_code}"
  exit 0
else
  echo "FAIL: ${TARGET_URL} returned HTTP ${http_code} (expected 200)" >&2
  exit 1
fi
