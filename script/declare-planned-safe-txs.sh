#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
# Adds the Safe transactions of each pending-bundles summary to the
# declaration file, `planned-safe-txs.json`, in the form
# `test/PlannedSafeTxs.t.sol` accepts: numbers as JSON numbers, `value` as a
# decimal string, `data` and `safeTxHash` in lower case, addresses
# checksummed. A declared transaction at the same chain and nonce is
# replaced: the new proposal takes that nonce. Entries are kept in chain and
# nonce order.
#
# usage: script/declare-planned-safe-txs.sh <planned-safe-txs.json> <summary.json>...
#
# The data is read from the summary by jq, never passed as a command
# argument, which Linux caps at 128 KiB. Needs jq and cast.
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: $0 <planned-safe-txs.json> <summary.json>..." >&2
  exit 2
fi
file=$1
shift
if [[ ! -f "${file}" ]]; then
  echo "${file} does not exist: nothing declared." >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
cp "${file}" "${work}/declared.json"

for summary in "$@"; do
  parts=$(jq -e '.partNonces | arrays | length' "${summary}")
  jq -e --argjson parts "${parts}" '.partValue | arrays | length == $parts and all(. == 0 or . == "0")' \
    "${summary}" >/dev/null || {
    echo "${summary}: partValue is not a zero value per transaction: nothing declared." >&2
    exit 1
  }
  safe=$(cast to-check-sum-address "$(jq -r .safe "${summary}")")
  for ((k = 0; k < parts; k++)); do
    to=$(cast to-check-sum-address "$(jq -r --argjson k "${k}" '.partTo[$k]' "${summary}")")
    jq --slurpfile summary "${summary}" --argjson k "${k}" --arg safe "${safe}" --arg to "${to}" '
      $summary[0] as $s
      | {
          chainId: ($s.chainId | tonumber), safe: $safe, nonce: ($s.partNonces[$k] | tonumber), to: $to,
          value: "0", data: ($s.partData[$k] | ascii_downcase), operation: ($s.partOperation[$k] | tonumber),
          safeTxHash: ($s.partSafeTxHashes[$k] | ascii_downcase)
        } as $entry
      | .transactions = ([.transactions[] | select(.chainId != $entry.chainId or .nonce != $entry.nonce)] + [$entry]
        | sort_by(.chainId, .nonce))
    ' "${work}/declared.json" >"${work}/next.json"
    mv "${work}/next.json" "${work}/declared.json"
  done
done
mv "${work}/declared.json" "${file}"
