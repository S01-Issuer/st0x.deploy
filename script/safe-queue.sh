#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Writes the Safe's queue, the proposed transactions it can still execute, to
# <out> as the parallel arrays `script/ProposePendingBundles.sol` and
# `StoxSafeBundleScript.setUp()` replay: `to`, `value`, `data`, `operation`,
# `nonce`, `safeTxHash`.
#
# Usage: script/safe-queue.sh <rpc-url-or-alias> <safe> <out>
#
# The queue is the Safe Queue Service's
# (https://docs.safe.global/core-api/safe-queue-service-overview), the service
# the Safe web app reads pending transactions from and writes proposals,
# confirmations and deletions to; Safe's migration guide says to read pending
# data from it. It is written in the format of `rainix-static safe-queue`, and
# must be one proposal per nonce from the Safe's on-chain nonce, without a gap.
# Which of two proposals at one nonce will execute is not known. The queue is
# replayed with `safeTxGas`, `baseGas`, `gasPrice`, `gasToken` and
# `refundReceiver` at zero, so a queued transaction that sets any of them is
# refused.
#
# The chain's Safe Transaction Service (its URL from the Safe config service)
# still copies proposals from and to the Queue Service, but not all of them, so
# it can hold fewer. It must report the Safe's nonce, and every proposal it
# lists from that nonce must be in the Queue Service's queue: one it alone holds
# could still be executed and is never proposed over. Otherwise nothing is
# written.
#
# Environment: SAFE_API_KEY (sent to the Queue Service when set), SAFE_API_URL
# (default https://api.safe.global/queue), SAFE_CONFIG_URL (default
# https://safe-config.safe.global), CURL and CAST (default curl and cast).

set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "usage: $0 <rpc-url-or-alias> <safe> <out>" >&2
  exit 2
fi
rpc=$1
safe=$2
out=$3
api=${SAFE_API_URL:-https://api.safe.global/queue}
config_api=${SAFE_CONFIG_URL:-https://safe-config.safe.global}
curl_cmd=${CURL:-curl}
cast_cmd=${CAST:-cast}

chain_id=$("${cast_cmd}" chain-id --rpc-url "${rpc}" | awk '{print $1}')
nonce=$("${cast_cmd}" call "${safe}" 'nonce()(uint256)' --rpc-url "${rpc}" | awk '{print $1}')

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
(
  umask 077
  echo "Accept: application/json" >"${work}/headers"
  cp "${work}/headers" "${work}/queue-headers"
  if [[ -n "${SAFE_API_KEY:-}" ]]; then
    echo "Authorization: Bearer ${SAFE_API_KEY}" >>"${work}/queue-headers"
  fi
)

queue_service_name="the Safe Queue Service"
# `get <service> <url> <file> [headers]` writes a 200 response's body to <file>,
# or fails. The headers default to the keyless ones; only the Queue Service is
# sent the key.
get() {
  local status headers=${4:-${work}/headers}
  status=$("${curl_cmd}" -sS --proto =https --connect-timeout 15 --max-time 60 -A st0x.deploy \
    -H "@${headers}" -o "$3" -w '%{http_code}' "$2")
  if [[ "${status}" != "200" ]]; then
    echo "GET $2: HTTP ${status}" >&2
    cat "$3" >&2 || true
    if [[ "${status}" =~ ^(401|403|429)$ ]]; then
      if [[ "$1" == "${queue_service_name}" ]] && ! grep -q '^Authorization:' "${headers}"; then
        echo "Keyless read refused or rate-limited by $1: rerun later, or give the run a read-only Safe" \
          "API key: SAFE_API_KEY by hand, the repository secret SAFE_API_READ_KEY in CI (README)." >&2
      else
        echo "Read refused or rate-limited by $1: rerun later." >&2
      fi
    fi
    exit 1
  fi
}

# `one_page` refuses a response that is not one whole page of results.
# `whole_queue($nonce)` also refuses a queue that is not one proposal per nonce
# from the Safe's nonce: two proposals at one nonce, a gap, or a first nonce off
# the Safe's.
cat >"${work}/whole-queue.jq" <<'JQ'
def nonce_of: if (.nonce | type) == "number" then .nonce
  elif (.nonce | type) == "string" and (.nonce | test("^[0-9]+$")) then (.nonce | tonumber)
  else error("queued transaction has no integer nonce: \(.)") end;
def one_page:
  if (.results | type) != "array" then error("multisig-transactions response has no results: \(.)")
  elif (.next // null) != null or (.count != (.results | length)) then error("the queue does not fit in one page")
  else . end;
def whole_queue($nonce):
  one_page
  | [.results[] | nonce_of] as $nonces
  | if ($nonces | length) != ($nonces | unique | length) then
      error("two proposals at one nonce (\([$nonces | group_by(.)[] | select(length > 1) | .[0]])): \($nonces)."
        + " Delete one or execute one (README), then rerun")
    elif $nonces != [range($nonce; $nonce + ($nonces | length))] then
      error("the queue \($nonces) is not one proposal per nonce from the Safe nonce \($nonce), without a gap")
    else . end;
JQ

service_config="${work}/config.json"
get "the Safe config service" "${config_api}/api/v1/chains/${chain_id}/" "${service_config}"
service=$(jq -r '.transactionService // empty' "${service_config}")
service=${service%/}
if [[ -z "${service}" ]]; then
  echo "The Safe config service names no Transaction Service for chain ${chain_id}." >&2
  exit 1
fi

get "the Safe Transaction Service" "${service}/api/v1/safes/${safe}/" "${work}/tx-safe.json"
service_nonce=$(jq -r '.nonce' "${work}/tx-safe.json")
if [[ "${service_nonce}" != "${nonce}" ]]; then
  echo "The Safe Transaction Service reports nonce ${service_nonce} for Safe ${safe} on chain ${chain_id}, the" \
    "chain ${nonce}: it has not caught up with the Safe's executed transactions. Rerun once it has." >&2
  exit 1
fi

queue_url="${api}/api/v1/multisig-transactions/queue?safes=${safe}:${chain_id}&nonceOrder=asc&limit=100"
get "${queue_service_name}" "${queue_url}" "${work}/queue.json" "${work}/queue-headers"
tx_url="${service}/api/v1/safes/${safe}/multisig-transactions/?executed=false&nonce__gte=${nonce}&ordering=nonce&limit=100"
get "the Safe Transaction Service" "${tx_url}" "${work}/tx-queue.json"

# The Queue Service's queue, in the format of `rainix-static safe-queue`: an
# integer nonce, a null `data` as "0x", a null `to` (the service's zero address)
# as the zero address, the other fields as the service gives them, keys sorted.
jq -S -L "${work}" --argjson nonce "${nonce}" --arg safe "${safe}" --arg chain "${chain_id}" '
  include "whole-queue"; whole_queue($nonce)
  | if any(.results[]; (.safe | ascii_downcase) != ($safe | ascii_downcase) or (.chainId | tostring) != $chain) then
      error("the Queue Service answered for another Safe or chain")
    else . end
  | def zero: . == null or (tostring | test("^(0|0x0{40})$"));
    (first(.results[]
      | select([.safeTxGas, .baseGas, .gasPrice, .gasToken, .refundReceiver] | any(zero | not))) // null) as $set
  | if $set != null then
      error("the queued transaction at nonce \($set | nonce_of) sets safeTxGas, baseGas, gasPrice, gasToken or"
        + " refundReceiver (\($set | {safeTxGas, baseGas, gasPrice, gasToken, refundReceiver})); the queue is"
        + " replayed with them at zero. Execute or delete it, then rerun")
    else . end
  | .results as $results
  | def field($key): if .[$key] == null then error("queued transaction has no \($key): \(.)") else .[$key] end;
    {
      to: [$results[] | .to // "0x0000000000000000000000000000000000000000"],
      value: [$results[] | field("value")],
      data: [$results[] | .data // "0x"],
      operation: [$results[] | field("operation")],
      nonce: [$results[] | nonce_of],
      safeTxHash: [$results[] | field("safeTxHash")]
    }
' "${work}/queue.json" >"${work}/out.json"

pairs='[.results[] | "\(.nonce | tostring):\(.safeTxHash | ascii_downcase)"]'
queue_service=$(jq -c "${pairs}" "${work}/queue.json")
only_transaction_service=$(jq -c -L "${work}" --argjson queue "${queue_service}" "include \"whole-queue\"; one_page
  | ${pairs} - \$queue" "${work}/tx-queue.json")
if [[ "${only_transaction_service}" != "[]" ]]; then
  echo "Nothing written: the Safe Transaction Service lists proposals for Safe ${safe} on chain ${chain_id}" \
    "from nonce ${nonce} that the Safe Queue Service, the queue the Safe web app shows, does not." >&2
  echo "Only in the Transaction Service (nonce:safeTxHash): ${only_transaction_service}" >&2
  echo "Queue Service                   (nonce:safeTxHash): ${queue_service}" >&2
  echo "Rerun in a minute: the services copy each other's writes within seconds. If it stays, the proposal can" \
    "still be executed: its proposer deletes it from the Transaction Service, or the owners execute a" \
    "transaction at its nonce (README)." >&2
  exit 1
fi

mkdir -p "$(dirname "${out}")"
cp "${work}/out.json" "${out}"
echo "Safe ${safe} on chain ${chain_id} at nonce ${nonce}; queued:"
cat "${out}"
