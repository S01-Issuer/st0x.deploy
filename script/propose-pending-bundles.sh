#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Proposes to the Safe Queue Service the transactions that
# `script/ProposePendingBundles.sol` wrote to <dir>, in nonce order, signed by
# the proposer key, which must be registered as a delegate (a "proposer" in the
# Safe web app) of one of the Safe's owners. A delegate's signature proposes
# only: it is not a confirmation.
#
# Usage: script/propose-pending-bundles.sh
#          [--allow-partial-at <rpc-url-or-alias>:<script>]
#          [--verify-only | --verified --expect-digest <sha256>]
#          <rpc-url-or-alias> <dir>
#        script/propose-pending-bundles.sh --digest <dir>
#
# Without a mode flag one run verifies and then proposes; that is how to run it
# by hand. The workflow splits the run so that `verify`, which runs every
# pending script with `ffi` on, runs in a job without either secret, and the
# keyed job on another runner gets only files that job verified:
# --verify-only stops after `verify`, needs no key, and prints, as its last
# line, `Digest: <sha256>` over <dir>'s summary.json and part files, refusing if
# they changed while `verify` ran. --verified skips `verify`, refuses unless the same
# files in <dir> have the digest --expect-digest gives, and does the rest.
# --digest prints that digest of <dir> and does nothing else: no key, no
# network, no forge.
#
# A summary whose authoring stopped at a script after some transactions is not
# proposed unless --allow-partial-at names that stop: the <rpc-url-or-alias>
# argument, a colon and the script (the summary's `stoppedAt`), as in
# `zerog:script/<name>.s.sol`. A fault in a script can stop authoring as its
# pre-flight refusing does, and every chain's line holds the same scripts, so a
# person reads the stop on one chain first, and accepts that stop only. A
# summary that did not stop is proposed whatever the flag names.
#
# A summary with a transaction that sends value is refused before any check or
# key, so none is proposed when a later one sends value: the service takes
# `value` as a JSON integer, which jq does not carry exactly past 2^53. A
# MultiSend sends none itself; a transaction of one call is that call, and may.
#
# It reads the Safe's nonce and queue and refuses if either differs from what
# the summary was authored on, then runs the combiner's `verify(string)`, which
# re-authors and re-executes every proposal against the live chain and that
# queue. `verify` takes minutes, so it then reads the nonce and queue again,
# refuses again on any difference, and runs `checkProposal(string)` on that
# fresh read; only then does it use the key, signing every transaction, and it
# reads the nonce and queue once more right before the first POST, refusing on
# any difference. Neither combiner run gets a key in its environment, but a
# process it starts can still read the environment this script was started
# with, and write to the files and the job's environment: hence --verify-only
# in a job without the secrets. Each proposal is read back
# from the service after its POST, whatever the POST answered: one that reads
# back is proposed; one that does not is refused when the POST answered a 4xx
# other than 409, and of unknown state otherwise. It stops at the first proposal
# that is not accepted with a 201 and read back, so a later one is never
# proposed without the one before it, and records each proposal's nonce, hash
# and state in <dir>/proposals.json as it goes: `posting` before its POST, so a
# run cancelled during a POST or its read-back still shows it, then `proposed`,
# `refused` or `unknown`.
#
# The proposer key is read from PROPOSER_PRIVATE_KEY and unset at once, so the
# processes this script starts do not inherit it: only the forge processes that
# derive its address and sign (`proposer()` and `proposerSignature(bytes32)` of
# the combiner) get it, in their environment, never on a command line, and
# their output is printed only as the address or signature.
#
# The queue is read with `rainix-static safe-queue`, the reader the author job
# runs, at the revision the workflow pins (RAINIX_SHA), which sends SAFE_API_KEY
# to the Safe Queue Service.
#
# Environment: PROPOSER_PRIVATE_KEY and SAFE_API_KEY (required, except with
# --verify-only), SAFE_API_URL (default https://api.safe.global/queue), CURL,
# CAST, FORGE and RAINIX_STATIC (default curl, cast, forge and rainix-static),
# PROPOSAL_ORIGIN_URL (optional, stored with each proposal), READ_BACK_DELAY
# (seconds between read-back attempts, default 5).

set -euo pipefail

usage() {
  echo "usage: $0 [--allow-partial-at <rpc-url-or-alias>:<script>]" \
    "[--verify-only | --verified --expect-digest <sha256>] <rpc-url-or-alias> <dir> | $0 --digest <dir>" >&2
  exit 2
}
# `digest <dir>` prints a sha256 over <dir>'s summary.json and part files, by
# name.
digest() {
  local files=("$1"/part-*.json)
  (cd "$1" && sha256sum summary.json "${files[@]##*/}") | sha256sum | cut -d ' ' -f 1
}
if [[ "${1:-}" == "--digest" ]]; then
  if [[ $# -ne 2 ]]; then
    usage
  fi
  digest "$2"
  exit 0
fi
allow_partial_at=""
expected_digest=""
mode=both
while [[ $# -gt 0 && "$1" == --* ]]; do
  case "$1" in
    --allow-partial-at)
      if [[ $# -lt 2 || -z "$2" ]]; then
        usage
      fi
      allow_partial_at=$2
      shift
      ;;
    --expect-digest)
      if [[ $# -lt 2 || -z "$2" ]]; then
        usage
      fi
      expected_digest=$2
      shift
      ;;
    --verify-only | --verified)
      if [[ "${mode}" != "both" ]]; then
        usage
      fi
      mode=${1#--}
      ;;
    *) usage ;;
  esac
  shift
done
if [[ $# -ne 2 ]]; then
  usage
fi
if [[ -n "${expected_digest}" && "${mode}" != "verified" ]]; then
  usage
fi
if [[ "${mode}" == "verified" && ! "${expected_digest}" =~ ^[0-9a-f]{64}$ ]]; then
  echo "--verified needs --expect-digest with the sha256 --verify-only printed for <dir>: nothing proposed." >&2
  exit 1
fi
rpc=$1
# Absolute, as the forge runs below start from the repo root.
dir=$(cd "$2" && pwd)
summary="${dir}/summary.json"
api=${SAFE_API_URL:-https://api.safe.global/queue}
curl_cmd=${CURL:-curl}
cast_cmd=${CAST:-cast}
forge_cmd=${FORGE:-forge}
rainix_static=${RAINIX_STATIC:-rainix-static}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
proposer_key=${PROPOSER_PRIVATE_KEY:-}
unset PROPOSER_PRIVATE_KEY

chain_id=$(jq -r .chainId "${summary}")
safe=$(jq -r .safe "${summary}")
# Fails on a summary whose partNonces is not an array, rather than reading it
# as nothing to propose.
parts=$(jq -e '.partNonces | arrays | length' "${summary}")
stopped=$(jq -r .stoppedAt "${summary}")
if [[ "${parts}" == "0" ]]; then
  if [[ -n "${stopped}" ]]; then
    echo "Stopped at ${stopped}, the first pending script, on chain ${chain_id}: nothing to propose."
  else
    echo "Nothing pending on chain ${chain_id}: nothing to propose."
  fi
  exit 0
fi
if [[ -n "${stopped}" && "${rpc}:${stopped}" != "${allow_partial_at}" ]]; then
  stop=$("${here}/pending-bundles-summary.sh" --stop-line "${dir}")
  message="Authoring on chain ${chain_id} stopped after ${parts} transaction(s)"
  if [[ -n "${allow_partial_at}" ]]; then
    message+=", not at ${allow_partial_at}, the stop accepted"
  fi
  message+=". ${stop}. A fault in a script can stop authoring as a refusal does, so nothing is proposed."
  message+=" Read the stop, then rerun with --allow-partial-at ${rpc}:${stopped} (the workflow's allow_partial_at)"
  message+=" to propose the transactions before it."
  if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    echo "::error title=Chain ${chain_id}: authoring stopped::${message}"
  fi
  echo "${message}" >&2
  exit 1
fi

# Fails on a summary whose partValue is not one value per transaction, rather
# than reading it as no value.
with_value=$(jq -er '.partNonces as $nonces | .partValue
  | if type == "array" and length == ($nonces | length)
    then [to_entries[] | select(.value != 0) | $nonces[.key]] | join(", ")
    else error("partValue is not one value per transaction") end' "${summary}")
if [[ -n "${with_value}" ]]; then
  echo "The transaction(s) at nonce ${with_value} send value, which is not proposed: nothing proposed." >&2
  exit 1
fi

verified_digest=$(digest "${dir}")
if [[ "${mode}" == "verified" && "${verified_digest}" != "${expected_digest}" ]]; then
  echo "The summary and part files in ${dir} are not the ones verified: digest ${verified_digest}, expected" \
    "${expected_digest}. Nothing proposed." >&2
  exit 1
fi

if [[ "${mode}" != "verify-only" ]]; then
  if [[ ! "${proposer_key}" =~ ^(0x)?[0-9a-fA-F]{64}$ ]]; then
    echo "PROPOSER_PRIVATE_KEY is not set to a 32-byte hex key." >&2
    exit 1
  fi
  proposer_key="0x${proposer_key#0x}"
  : "${SAFE_API_KEY:?SAFE_API_KEY is not set}"
fi

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
headers="${work}/headers"
if [[ "${mode}" != "verify-only" ]]; then
  (
    umask 077
    printf 'Accept: application/json\nContent-Type: application/json\nAuthorization: Bearer %s\n' \
      "${SAFE_API_KEY}" >"${headers}"
  )
fi

# `with_key <sig> [arg]` prints what the combiner's <sig> returns, run with the
# proposer key in its environment only, and without SAFE_API_KEY. The key is a
# shell assignment in a subshell, so no process's arguments hold it. Not
# `--json`: its traces would carry the key. The output is never printed, and
# nothing at all on failure.
with_key() {
  local out value
  if ! out=$(
    cd "${here}/.." || exit 1
    unset SAFE_API_KEY
    PROPOSER_PRIVATE_KEY="${proposer_key}" "${forge_cmd}" script script/ProposePendingBundles.sol --sig "$@" 2>/dev/null
  ); then
    echo "forge could not run $1 with the proposer key." >&2
    return 1
  fi
  value=$(awk '/^== Return ==$/ { found = 1; next } found && /^0: / { print $3; exit }' <<<"${out}")
  if [[ -z "${value}" ]]; then
    echo "forge returned nothing for $1." >&2
    return 1
  fi
  echo "${value}"
}

# `request <method> <url> [body]` prints the HTTP status; the body is in ${work}/response.json.
request() {
  local args=(-sS --proto "=https" --connect-timeout 15 --max-time 60 -A st0x.deploy -H "@${headers}"
    -o "${work}/response.json" -w '%{http_code}' -X "$1")
  if [[ $# -eq 3 ]]; then
    args+=(--data-binary "@$3")
  fi
  "${curl_cmd}" "${args[@]}" "$2"
}

# `read_live_queue <file>` writes the Safe's queue to <file>, and refuses unless
# the Safe's nonce and queue are the ones the summary was authored on.
read_live_queue() {
  local live_nonce authored_nonce authored_queue live_queue
  live_nonce=$("${cast_cmd}" call "${safe}" 'nonce()(uint256)' --rpc-url "${rpc}" | awk '{print $1}')
  authored_nonce=$(jq -r .liveNonce "${summary}")
  if [[ "${live_nonce}" != "${authored_nonce}" ]]; then
    echo "The Safe's nonce moved from ${authored_nonce} to ${live_nonce} since authoring: nothing proposed." >&2
    exit 1
  fi
  if ! SAFE_API_URL="${api}" "${rainix_static}" safe-queue "${rpc}" "${safe}" "$1"; then
    echo "rainix-static safe-queue could not read the Safe's queue: nothing proposed." >&2
    exit 1
  fi
  authored_queue=$(jq -c '{nonce: .queueNonces, safeTxHash: [.queueSafeTxHashes[] | ascii_downcase]}' "${summary}")
  live_queue=$(jq -c '{nonce: .nonce, safeTxHash: [.safeTxHash[] | ascii_downcase]}' "$1")
  if [[ "${authored_queue}" != "${live_queue}" ]]; then
    echo "The Safe's queue changed since authoring: nothing proposed." >&2
    echo "Authored on: ${authored_queue}" >&2
    echo "Now:         ${live_queue}" >&2
    exit 1
  fi
}

# `combiner <sig> <queue>` runs the combiner's <sig> on <dir> with the queue in
# <queue>, without SAFE_API_KEY; the proposer key is not in the environment.
combiner() {
  if ! (cd "${here}/.." && unset SAFE_API_KEY && SAFE_QUEUE="$2" "${forge_cmd}" script \
    script/ProposePendingBundles.sol --sig "$1" "${dir}" --rpc-url "${rpc}" --no-storage-caching); then
    echo "$1 refused the transactions in ${dir}: nothing proposed." >&2
    exit 1
  fi
}

# Cleared before the first read, so a run that stops early never shows the
# proposals of an earlier run as its own.
proposals="${dir}/proposals.json"
if [[ "${mode}" != "verify-only" ]]; then
  echo '[]' >"${proposals}"
fi

# The combiner reads the queue only under `out/`, as the summary's directory is.
if [[ "${mode}" != "verified" ]]; then
  read_live_queue "${dir}/safe-queue-verify.json"
  combiner 'verify(string)' "${dir}/safe-queue-verify.json"
  if [[ "$(digest "${dir}")" != "${verified_digest}" ]]; then
    echo "The summary or a part file in ${dir} changed while verify ran: nothing proposed." >&2
    exit 1
  fi
fi
if [[ "${mode}" == "verify-only" ]]; then
  echo "Verified the transactions in ${dir}; propose them with --verified --expect-digest and this digest."
  echo "Digest: ${verified_digest}"
  exit 0
fi
read_live_queue "${dir}/safe-queue-live.json"
combiner 'checkProposal(string)' "${dir}/safe-queue-live.json"

proposer=$(with_key 'proposer()')
status=$(request GET "${api}/api/v1/delegates?delegate=${proposer}&limit=100")
if [[ "${status}" != "200" ]]; then
  echo "GET delegates: HTTP ${status}" >&2
  exit 1
fi
if ! jq -e --arg safe "${safe}" --arg chain "${chain_id}" '
  any(.results[];
    (.safe == null or (.safe | ascii_downcase) == ($safe | ascii_downcase))
    and (.chainId == null or (.chainId | tostring) == "0" or (.chainId | tostring) == $chain))
' "${work}/response.json" >/dev/null; then
  echo "The proposer ${proposer} is not a delegate for Safe ${safe} on chain ${chain_id}: nothing proposed." >&2
  echo "An owner registers it once, as a proposer in the Safe web app (see README)." >&2
  exit 1
fi

# `read_back <hash> <nonce>` succeeds when the service returns the proposal
# <hash> at <nonce> for the Safe, trying three times.
read_back() {
  local attempt status
  for attempt in 1 2 3; do
    if status=$(request GET "${api}/api/v1/multisig-transactions/$1") && [[ "${status}" == "200" ]] \
      && jq -e --argjson nonce "$2" --arg safe "${safe}" --arg hash "$1" '
        (.safeTxHash | ascii_downcase) == ($hash | ascii_downcase) and (.nonce | tonumber) == $nonce
          and (.safe | ascii_downcase) == ($safe | ascii_downcase)
      ' "${work}/response.json" >/dev/null; then
      return 0
    fi
    if [[ "${attempt}" -lt 3 ]]; then
      sleep "${READ_BACK_DELAY:-5}"
    fi
  done
  return 1
}

# `record <nonce> <hash>` adds a proposal to <dir>/proposals.json as `posting`.
record() {
  jq --argjson nonce "$1" --arg hash "$2" '. + [{nonce: $nonce, safeTxHash: $hash, state: "posting"}]' \
    "${proposals}" >"${work}/proposals.json"
  mv "${work}/proposals.json" "${proposals}"
}

# `settle <state>` sets the state of the last proposal in <dir>/proposals.json.
settle() {
  jq --arg state "$1" '.[-1].state = $state' "${proposals}" >"${work}/proposals.json"
  mv "${work}/proposals.json" "${proposals}"
}

# `field <name> <k>` prints the summary's <name>[k].
field() {
  jq -r --argjson k "$2" ".$1[\$k]" "${summary}"
}

# Every proposal is signed before the first POST, so the nonce and queue are
# read for the last time right before it.
zero=0x0000000000000000000000000000000000000000
for ((k = 0; k < parts; k++)); do
  # The proposal is the summary's fields that `checkProposal` checked, the Safe
  # hashing them to the summary's hash, taken from the summary file itself: the
  # data never passes through a command argument, which Linux caps at 128 KiB.
  signature=$(with_key 'proposerSignature(bytes32)' "$(field partSafeTxHashes "${k}")")
  jq --argjson k "${k}" --arg signature "${signature}" --arg zero "${zero}" \
    --arg notes "ST0x pending migrations $((k + 1)) of ${parts}" --arg originUrl "${PROPOSAL_ORIGIN_URL:-}" '
    {
      chainId: .chainId, safe: .safe, to: .partTo[$k], value: 0, data: .partData[$k],
      operation: .partOperation[$k], safeTxGas: 0, baseGas: 0, gasPrice: 0, gasToken: $zero,
      refundReceiver: $zero, nonce: .partNonces[$k], signatures: [$signature], originName: "st0x.deploy",
      notes: $notes
    } + (if $originUrl == "" then {} else {originUrl: $originUrl} end)
  ' "${summary}" >"${work}/proposal-${k}.json"
done
read_live_queue "${dir}/safe-queue-post.json"

for ((k = 0; k < parts; k++)); do
  nonce=$(field partNonces "${k}")
  hash=$(field partSafeTxHashes "${k}")
  record "${nonce}" "${hash}"

  # A POST that fails, in transit or with an error status, may still have stored
  # the proposal, so its state is read back either way.
  rm -f "${work}/response.json"
  if status=$(request POST "${api}/api/v1/multisig-transactions" "${work}/proposal-${k}.json"); then
    answer="the service answered HTTP ${status}"
  else
    answer="curl failed"
    status=""
  fi
  if [[ "${status}" != "201" && -s "${work}/response.json" ]]; then
    cat "${work}/response.json" >&2
    echo >&2
  fi
  if ! read_back "${hash}" "${nonce}"; then
    # A 4xx other than 409 (a conflict, which may mean it is stored) is a
    # definite refusal; a timeout, a transfer error or a 5xx is not.
    if [[ "${status}" =~ ^4[0-9][0-9]$ && "${status}" != "409" ]]; then
      settle refused
      echo "Nonce ${nonce}: ${answer} for the proposal ${hash}, which does not read back: refused, not proposed." \
        "Nothing after it proposed." >&2
      exit 1
    fi
    settle unknown
    echo "Nonce ${nonce}: ${answer}, and the proposal ${hash} does not read back: state unknown, check the queue" \
      "before rerunning. Nothing after it proposed." >&2
    exit 1
  fi
  settle proposed
  if [[ "${status}" != "201" ]]; then
    echo "Nonce ${nonce}: ${answer}, but the proposal ${hash} reads back: proposed. Nothing after it proposed:" \
      "rerun the whole workflow, which authors on top of it." >&2
    exit 1
  fi
  echo "Proposed nonce ${nonce}: ${hash}"
done
