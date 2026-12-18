#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for `rainix-static safe-queue <rpc> <safe> <out>` in tests: writes
# STUB_DIR/queue.json, already in the reader's format, to <out>, or fails with
# the status in STUB_DIR/queue-exit when that exists. Its arguments are logged
# to STUB_DIR/argv.log, and each read to STUB_DIR/queue-reads.log, with the
# SAFE_API_KEY in its environment at the end of the line: " api-key" for the
# Safe API key in STUB_DIR/safe-api-key, " read-key" for another, nothing for
# none. It fails when the Google credentials or SAFE_API_READ_KEY are in its
# environment. When
# STUB_DIR/rewrite-at-last-read exists, the read to safe-queue-post.json, the
# last before the first POST, also moves every nonce and hash in the summary
# next to <out>.

set -euo pipefail

echo "rainix-static $*" >>"${STUB_DIR}/argv.log"
for name in GOOGLE_APPLICATION_CREDENTIALS CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE GOOGLE_GHA_CREDS_PATH \
  ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN SAFE_API_READ_KEY; do
  if [[ -n "${!name:-}" ]]; then
    echo "${name} reached rainix-static" >&2
    exit 3
  fi
done
if [[ "$1" != "safe-queue" || $# -ne 4 ]]; then
  exit 2
fi
key=""
if [[ -n "${SAFE_API_KEY:-}" && "${SAFE_API_KEY}" == "$(cat "${STUB_DIR}/safe-api-key")" ]]; then
  key=" api-key"
elif [[ -n "${SAFE_API_KEY:-}" ]]; then
  key=" read-key"
fi
echo "safe-queue $3${key}" >>"${STUB_DIR}/queue-reads.log"
if [[ -f "${STUB_DIR}/queue-exit" ]]; then
  echo "safe-queue: refused" >&2
  exit "$(cat "${STUB_DIR}/queue-exit")"
fi
cp "${STUB_DIR}/queue.json" "$4"
if [[ -f "${STUB_DIR}/rewrite-at-last-read" && "${4##*/}" == "safe-queue-post.json" ]]; then
  summary="$(dirname "$4")/summary.json"
  jq '.partNonces |= map(. + 100) | .partSafeTxHashes |= map("0x" + ("11" * 32))' "${summary}" >"${summary}.next"
  mv "${summary}.next" "${summary}"
fi
