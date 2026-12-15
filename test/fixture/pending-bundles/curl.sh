#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for curl against the Safe config service (https://safe-config.test),
# the Safe Transaction Service it names (https://tx.test) and the Safe Queue
# Service in tests: answers from the files under STUB_DIR, logs every request to
# STUB_DIR/requests.log, with whether its header file holds an Authorization
# header (" auth" at the end of the line). The queue is answered with
# the status in STUB_DIR/queue-status, the config service and the Transaction
# Service with those in STUB_DIR/config-status and STUB_DIR/tx-status, 200 by
# default.

set -euo pipefail

method=GET
out=""
url=""
auth=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -X) method=$2; shift 2 ;;
    -o) out=$2; shift 2 ;;
    -H)
      if grep -q '^Authorization:' "${2#@}"; then
        auth=" auth"
      fi
      shift 2
      ;;
    -A | -w | --proto | --connect-timeout | --max-time) shift 2 ;;
    https://*) url=$1; shift ;;
    *) shift ;;
  esac
done
echo "${method} ${url}${auth}" >>"${STUB_DIR}/requests.log"

case "${method} ${url}" in
  "GET https://safe-config.test/api/v1/chains/"*)
    cp "${STUB_DIR}/config.json" "${out}"
    cat "${STUB_DIR}/config-status" 2>/dev/null || printf 200
    ;;
  "GET https://tx.test/api/v1/safes/"*"/multisig-transactions/?"*)
    cp "${STUB_DIR}/tx-queue.json" "${out}"
    cat "${STUB_DIR}/tx-status" 2>/dev/null || printf 200
    ;;
  "GET https://tx.test/api/v1/safes/"*"/")
    cp "${STUB_DIR}/tx-safe.json" "${out}"
    cat "${STUB_DIR}/tx-status" 2>/dev/null || printf 200
    ;;
  "GET "*"/api/v1/multisig-transactions/queue?"*)
    cp "${STUB_DIR}/queue.json" "${out}"
    cat "${STUB_DIR}/queue-status" 2>/dev/null || printf 200
    ;;
  *)
    echo '{}' >"${out}"
    printf 404
    ;;
esac
