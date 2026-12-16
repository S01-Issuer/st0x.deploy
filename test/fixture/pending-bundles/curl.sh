#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for curl against the Safe config service (https://safe-config.test),
# the Safe Transaction Service it names (https://tx.test) and the Safe Queue
# Service in tests: answers from the files under STUB_DIR, logs every request to
# STUB_DIR/requests.log, with whether its header file holds an Authorization
# header (" auth" at the end of the line), and keeps
# each accepted proposal as STUB_DIR/posted-<n>.json. The queue is answered with
# the status in STUB_DIR/queue-status, the config service and the Transaction
# Service with those in STUB_DIR/config-status and STUB_DIR/tx-status, 200 by
# default. A POST is answered with
# the status in STUB_DIR/post-status-<n>, 201 by default, and stored when it is
# 201 or STUB_DIR/post-stored-<n> exists; it fails in transit, with the curl
# exit code in STUB_DIR/post-curl-exit-<n>, when that exists, and is then stored
# only when STUB_DIR/post-stored-<n> exists. Each POST keeps the record of
# proposals in the directory above STUB_DIR, as it stands while the POST runs,
# as STUB_DIR/proposals-at-post-<n>.json. A proposal reads back
# under the hash STUB_DIR/hash-<nonce> holds for its nonce, or as
# STUB_DIR/readback.json when that exists.

set -euo pipefail

method=GET
out=""
body=""
url=""
auth=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -X) method=$2; shift 2 ;;
    -o) out=$2; shift 2 ;;
    --data-binary) body=${2#@}; shift 2 ;;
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

posted() {
  find "${STUB_DIR}" -maxdepth 1 -name 'posted-*.json' | wc -l | tr -d ' '
}

case "${method} ${url}" in
  "GET https://safe-config.test/api/v1/chains/"*)
    if [[ -z "${out}" ]]; then
      cat "${STUB_DIR}/config.json"
      exit 0
    fi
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
  "GET "*"/api/v1/delegates?"*)
    cp "${STUB_DIR}/delegates.json" "${out}"
    printf 200
    ;;
  "POST "*"/api/v1/multisig-transactions")
    n=$(find "${STUB_DIR}" -maxdepth 1 -name 'post-attempt-*' | wc -l | tr -d ' ')
    touch "${STUB_DIR}/post-attempt-${n}"
    if [[ -f "${STUB_DIR}/../proposals.json" ]]; then
      cp "${STUB_DIR}/../proposals.json" "${STUB_DIR}/proposals-at-post-${n}.json"
    fi
    status=$(cat "${STUB_DIR}/post-status-${n}" 2>/dev/null || echo 201)
    if [[ -f "${STUB_DIR}/post-curl-exit-${n}" ]]; then
      status=000
    fi
    if [[ "${status}" == "201" || -f "${STUB_DIR}/post-stored-${n}" ]]; then
      cp "${body}" "${STUB_DIR}/posted-$(posted).json"
    fi
    if [[ -f "${STUB_DIR}/post-curl-exit-${n}" ]]; then
      echo "curl: (28) Operation timed out" >&2
      exit "$(cat "${STUB_DIR}/post-curl-exit-${n}")"
    fi
    echo '{}' >"${out}"
    printf '%s' "${status}"
    ;;
  "GET "*"/api/v1/multisig-transactions/0x"*)
    asked=${url##*/}
    if [[ -f "${STUB_DIR}/readback.json" ]]; then
      cp "${STUB_DIR}/readback.json" "${out}"
      printf 200
      exit 0
    fi
    for proposal in "${STUB_DIR}"/posted-*.json; do
      [[ -f "${proposal}" ]] || continue
      nonce=$(jq -r .nonce "${proposal}")
      if [[ "$(tr '[:upper:]' '[:lower:]' <"${STUB_DIR}/hash-${nonce}")" == "${asked,,}" ]]; then
        jq --arg hash "${asked}" '{safeTxHash: $hash, nonce: (.nonce | tostring), safe: .safe}' "${proposal}" >"${out}"
        printf 200
        exit 0
      fi
    done
    echo '{}' >"${out}"
    printf 404
    ;;
  *)
    echo '{}' >"${out}"
    printf 404
    ;;
esac
