#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for `forge script`, of an author's script and of
# `script/SafeProposer.sol`, in tests, and logs its arguments to
# STUB_DIR/argv.log. Every signature fails when the Google
# credentials, SAFE_API_KEY or SAFE_API_READ_KEY are in its environment.
#
# `verify(string)` and `checkProposal(string)` fail unless SAFE_QUEUE names a
# file, and otherwise exit with the status in STUB_DIR/forge-<name>-status, 0
# by default. `verify(string)` then moves STUB_DIR/queue-after-verify.json, when
# it exists, into the queue the reader returns, as a proposal made while it runs
# would, and, when STUB_DIR/rewrite-during-verify exists, appends to the summary
# it verifies. `checkProposal(string)` moves STUB_DIR/queue-after-check.json in
# the same way, and, when STUB_DIR/rewrite-after-check exists, appends to the
# summary it checked once it has checked it.
#
# `proposerAddress(bytes,address)` and `proposerSignature(bytes32,bytes,address)`
# run the real forge when STUB_DIR/real-forge exists. Otherwise they answer as
# `SafeProposer` does for the test key, in forge's `== Return ==` output:
# `proposerAddress` returns STUB_DIR/kms-address when given the public key in
# STUB_DIR/public-key.hex and that address, and `proposerSignature` returns
# STUB_DIR/sig-<hash hex> when given the DER in STUB_DIR/kms-sig-<hash hex>.der
# and that address; any other input reverts.

set -euo pipefail

echo "forge $*" >>"${STUB_DIR}/argv.log"

for name in GOOGLE_APPLICATION_CREDENTIALS CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE GOOGLE_GHA_CREDS_PATH \
  ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN SAFE_API_KEY SAFE_API_READ_KEY; do
  if [[ -n "${!name:-}" ]]; then
    echo "${name} reached forge" >&2
    exit 3
  fi
done

args=("$@")
sig=""
params=()
for ((i = 0; i < ${#args[@]}; i++)); do
  if [[ "${args[i]}" == "--sig" ]]; then
    sig=${args[i + 1]}
    for ((j = i + 2; j < ${#args[@]}; j++)); do
      [[ "${args[j]}" == --* ]] && break
      params+=("${args[j]}")
    done
    break
  fi
done

lower() {
  tr '[:upper:]' '[:lower:]' <<<"$1"
}

case "${sig}" in
  'verify(string)' | 'checkProposal(string)')
    if [[ ! -f "${SAFE_QUEUE:-}" ]]; then
      echo "SAFE_QUEUE names no file" >&2
      exit 3
    fi
    if [[ "${sig}" == 'verify(string)' && -f "${STUB_DIR}/queue-after-verify.json" ]]; then
      mv "${STUB_DIR}/queue-after-verify.json" "${STUB_DIR}/queue.json"
    fi
    if [[ "${sig}" == 'checkProposal(string)' && -f "${STUB_DIR}/queue-after-check.json" ]]; then
      mv "${STUB_DIR}/queue-after-check.json" "${STUB_DIR}/queue.json"
    fi
    if [[ "${sig}" == 'verify(string)' && -f "${STUB_DIR}/rewrite-during-verify" ]]; then
      echo " " >>"${params[0]}/summary.json"
    fi
    if [[ "${sig}" == 'checkProposal(string)' && -f "${STUB_DIR}/rewrite-after-check" ]]; then
      echo " " >>"${params[0]}/summary.json"
    fi
    exit "$(cat "${STUB_DIR}/forge-${sig%%(*}-status" 2>/dev/null || echo 0)"
    ;;
  'proposerAddress(bytes,address)' | 'proposerSignature(bytes32,bytes,address)')
    if [[ -f "${STUB_DIR}/real-forge" ]]; then
      exec forge "$@"
    fi
    address=$(cat "${STUB_DIR}/kms-address")
    ;;
  *) exit 1 ;;
esac

case "${sig}" in
  'proposerAddress(bytes,address)')
    if [[ "$(lower "${params[0]}")" != "0x$(cat "${STUB_DIR}/public-key.hex")" ]] \
      || [[ "$(lower "${params[1]}")" != "$(lower "${address}")" ]]; then
      echo "Error: script failed: UnexpectedProposer" >&2
      exit 1
    fi
    type=address
    value=${address}
    ;;
  'proposerSignature(bytes32,bytes,address)')
    hash=$(lower "${params[0]#0x}")
    if [[ ! -f "${STUB_DIR}/kms-sig-${hash}.der" ]] \
      || [[ "$(lower "${params[1]}")" != "0x$(cat "${STUB_DIR}/kms-sig-${hash}.der")" ]] \
      || [[ "$(lower "${params[2]}")" != "$(lower "${address}")" ]]; then
      echo "Error: script failed: ProposerNotRecovered" >&2
      exit 1
    fi
    type=bytes
    value=$(cat "${STUB_DIR}/sig-${hash}")
    ;;
esac
printf 'Script ran successfully.\n\n== Return ==\n0: %s %s\n' "${type}" "${value}"
