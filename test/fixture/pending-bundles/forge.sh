#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for `forge script script/ProposePendingBundles.sol` in tests: answers
# `proposer()` and `proposerSignature(bytes32)` from the key in the environment,
# in forge's `== Return ==` output, and logs its arguments to
# STUB_DIR/argv.log. `verify(string)` and `checkProposal(string)` fail unless
# SAFE_QUEUE names a file and neither key is in their environment, and
# otherwise exit with the status in STUB_DIR/forge-<name>-status, 0 by default.
# `verify(string)` then moves STUB_DIR/queue-after-verify.json, when it exists,
# into both services' queues, as a proposal made while it runs would, and, when
# STUB_DIR/rewrite-during-verify exists, appends to the summary it verifies.
# `checkProposal(string)` moves STUB_DIR/queue-after-check.json in the same way.
# `proposer()` and `proposerSignature(bytes32)` fail when SAFE_API_KEY is in
# their environment.

set -euo pipefail

echo "forge $*" >>"${STUB_DIR}/argv.log"

sig=""
arg=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --sig) sig=$2; arg=${3:-}; shift 2 ;;
    *) shift ;;
  esac
done

case "${sig}" in
  'proposer()' | 'proposerSignature(bytes32)')
    if [[ -n "${SAFE_API_KEY:-}" ]]; then
      echo "SAFE_API_KEY reached ${sig}" >&2
      exit 3
    fi
    ;;
esac

case "${sig}" in
  'verify(string)' | 'checkProposal(string)')
    if [[ -n "${PROPOSER_PRIVATE_KEY:-}" || -n "${SAFE_API_KEY:-}" ]]; then
      echo "a key reached ${sig}" >&2
      exit 3
    fi
    if [[ ! -f "${SAFE_QUEUE:-}" ]]; then
      echo "SAFE_QUEUE names no file" >&2
      exit 3
    fi
    if [[ "${sig}" == 'verify(string)' && -f "${STUB_DIR}/queue-after-verify.json" ]]; then
      mv "${STUB_DIR}/tx-queue-after-verify.json" "${STUB_DIR}/tx-queue.json"
      mv "${STUB_DIR}/queue-after-verify.json" "${STUB_DIR}/queue.json"
    fi
    if [[ "${sig}" == 'checkProposal(string)' && -f "${STUB_DIR}/queue-after-check.json" ]]; then
      mv "${STUB_DIR}/tx-queue-after-check.json" "${STUB_DIR}/tx-queue.json"
      mv "${STUB_DIR}/queue-after-check.json" "${STUB_DIR}/queue.json"
    fi
    if [[ "${sig}" == 'verify(string)' && -f "${STUB_DIR}/rewrite-during-verify" ]]; then
      echo " " >>"${arg}/summary.json"
    fi
    exit "$(cat "${STUB_DIR}/forge-${sig%%(*}-status" 2>/dev/null || echo 0)"
    ;;
  'proposer()')
    type=address
    value=$(cast wallet address --private-key "${PROPOSER_PRIVATE_KEY}")
    ;;
  'proposerSignature(bytes32)')
    type=bytes
    value=$(cast wallet sign --no-hash --private-key "${PROPOSER_PRIVATE_KEY}" "${arg}")
    ;;
  *) exit 1 ;;
esac
printf 'Script ran successfully.\n\n== Return ==\n0: %s %s\n' "${type}" "${value}"
