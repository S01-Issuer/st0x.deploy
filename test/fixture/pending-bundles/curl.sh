#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for curl against the Safe config service (https://safe-config.test),
# the Safe Queue Service, Cloud KMS and Secret Manager in tests: answers from the
# files under STUB_DIR, logs its arguments to STUB_DIR/argv.log and every
# request to STUB_DIR/requests.log, with the bearer its header file holds
# (" auth" for the Safe API key in STUB_DIR/safe-api-key, " google" for the
# access token in STUB_DIR/token, " other" for any other), and keeps each
# accepted proposal as STUB_DIR/posted-<n>.json. The config service answers with
# STUB_DIR/config.json. KMS answers the public key with
# STUB_DIR/kms-public-key.json and a signature of a digest with
# STUB_DIR/kms-sig-<digest hex>.b64, the base64 DER KMS returns, logging
# "SIGN <digest hex>" and, when STUB_DIR/rewrite-at-sign exists, appending to
# the summary in the directory above STUB_DIR; Secret Manager answers with STUB_DIR/safe-api-key. Both
# answer a signature or a secret 403 until STUB_DIR/grant-active exists, a
# signature with the status in STUB_DIR/kms-sign-status when that exists (000
# fails in transit, as curl does on a timeout, printing no status), once
# with the status in STUB_DIR/kms-sign-status-once, which it then removes, a
# secret with the status in STUB_DIR/secret-status, and the secret, when that
# exists, and
# 401 to a request without the access token. A POST is answered with
# the status in STUB_DIR/post-status-<n>, 201 by default, and stored when it is
# 201 or STUB_DIR/post-stored-<n> exists; it fails in transit, with the curl
# exit code in STUB_DIR/post-curl-exit-<n>, when that exists, and is then stored
# only when STUB_DIR/post-stored-<n> exists. Each POST keeps the record of
# proposals in the directory above STUB_DIR, as it stands while the POST runs,
# as STUB_DIR/proposals-at-post-<n>.json. A proposal reads back
# under the hash STUB_DIR/hash-<nonce> holds for its nonce, or as
# STUB_DIR/readback.json when that exists. It fails when the Google credentials
# or SAFE_API_READ_KEY are in its environment: it gets the access token and the
# Safe API key from its header files only.

set -euo pipefail

for name in GOOGLE_APPLICATION_CREDENTIALS CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE GOOGLE_GHA_CREDS_PATH \
  ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN SAFE_API_READ_KEY; do
  if [[ -n "${!name:-}" ]]; then
    echo "${name} reached curl" >&2
    exit 3
  fi
done

method=GET
out=""
body=""
url=""
auth=""
echo "curl $*" >>"${STUB_DIR}/argv.log"
while [[ $# -gt 0 ]]; do
  case "$1" in
    -X) method=$2; shift 2 ;;
    -o) out=$2; shift 2 ;;
    --data-binary) body=${2#@}; shift 2 ;;
    -H)
      if grep -qxF "Authorization: Bearer $(cat "${STUB_DIR}/safe-api-key")" "${2#@}"; then
        auth=" auth"
      elif grep -qxF "Authorization: Bearer $(cat "${STUB_DIR}/token")" "${2#@}"; then
        auth=" google"
      elif grep -q '^Authorization:' "${2#@}"; then
        auth=" other"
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

# `google <status> [file]` answers a Google API call: 401 without the access
# token, else <status> with [file] as the body.
google() {
  if [[ "${auth}" != " google" ]]; then
    echo '{"error":{"code":401}}' >"${out}"
    printf 401
  elif [[ "$1" == "200" ]]; then
    cp "$2" "${out}"
    printf 200
  else
    echo "{\"error\":{\"code\":$1}}" >"${out}"
    printf '%s' "$1"
  fi
}

case "${method} ${url}" in
  "GET https://safe-config.test/api/v1/chains/"*) cat "${STUB_DIR}/config.json" ;;
  "GET https://cloudkms.googleapis.com/v1/"*"/publicKey")
    google "$(cat "${STUB_DIR}/kms-public-key-status" 2>/dev/null || echo 200)" "${STUB_DIR}/kms-public-key.json"
    ;;
  "POST https://cloudkms.googleapis.com/v1/"*":asymmetricSign")
    digest=$(jq -r .digest.sha256 "${body}" | base64 -d | od -An -v -tx1 | tr -d ' \n')
    echo "SIGN ${digest}" >>"${STUB_DIR}/requests.log"
    if [[ -f "${STUB_DIR}/rewrite-at-sign" ]]; then
      echo " " >>"${STUB_DIR}/../summary.json"
    fi
    name=${url#https://cloudkms.googleapis.com/v1/}
    if [[ ! -f "${STUB_DIR}/grant-active" ]]; then
      google 403
    elif [[ "$(cat "${STUB_DIR}/kms-sign-status" 2>/dev/null)" == "000" ]]; then
      echo "curl: (28) Operation timed out" >&2
      exit 28
    elif [[ -f "${STUB_DIR}/kms-sign-status" ]]; then
      google "$(cat "${STUB_DIR}/kms-sign-status")"
    elif [[ -f "${STUB_DIR}/kms-sign-status-once" ]]; then
      once=$(cat "${STUB_DIR}/kms-sign-status-once")
      rm "${STUB_DIR}/kms-sign-status-once"
      google "${once}"
    elif [[ -f "${STUB_DIR}/kms-sig-${digest}.b64" ]]; then
      jq -n --arg name "${name%:asymmetricSign}" --rawfile signature "${STUB_DIR}/kms-sig-${digest}.b64" \
        '{name: $name, signature: ($signature | rtrimstr("\n")), protectionLevel: "HSM"}' >"${STUB_DIR}/kms-sign.json"
      google 200 "${STUB_DIR}/kms-sign.json"
    else
      google 400
    fi
    ;;
  "GET https://secretmanager.googleapis.com/v1/"*"/versions/latest:access")
    if [[ ! -f "${STUB_DIR}/grant-active" ]]; then
      google 403
    elif [[ -f "${STUB_DIR}/secret-status" ]]; then
      jq -n --arg data "$(base64 <"${STUB_DIR}/safe-api-key" | tr -d '\n')" '{payload: {data: $data}}' >"${out}"
      cat "${STUB_DIR}/secret-status"
    else
      jq -n --arg data "$(base64 <"${STUB_DIR}/safe-api-key" | tr -d '\n')" '{payload: {data: $data}}' \
        >"${STUB_DIR}/secret.json"
      google 200 "${STUB_DIR}/secret.json"
    fi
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
