#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Prints, as markdown, what `script/ProposePendingBundles.sol` wrote to <dir>:
# per Safe transaction its nonce, the `safeTxHash` signers compare on their
# device, the gas estimate and the migrations inside, each with the positions
# of its calls in the transaction as its name gives them, the commit the run was
# on (`commit`) and the rainix revision that read the queue (`rainix`), when the
# workflow recorded them, with the commands that check the transactions before
# signing, plus where authoring stopped, with the script's decoded error, the
# Safe's queue in the Safe web app, and, once `script/propose-pending-bundles.sh`
# has run on <dir>, the state of each transaction it proposed (`proposals.json`),
# one still `posting`, as a run stopped during its POST leaves it, shown as of
# unknown state, with the proposer and its signature.
#
# Usage: script/pending-bundles-summary.sh <network> <dir> <verb>
#        script/pending-bundles-summary.sh --stop-line <dir>
#
# With --stop-line it prints only "Stopped at `<script>`: <error>", or nothing
# when authoring did not stop.
#
# The error is decoded with the error signatures in the stopping script's build
# artifacts under out/, so run it after `forge build`; an error it cannot decode
# is printed as hex. Environment: CURL and CAST (default curl and cast),
# SAFE_CONFIG_URL (default https://safe-config.safe.global).

set -euo pipefail
# It needs no Google credentials, and the proposing job runs it after signing
# in: no process it starts gets them.
unset GOOGLE_APPLICATION_CREDENTIALS CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE GOOGLE_GHA_CREDS_PATH \
  ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN

curl_cmd=${CURL:-curl}
cast_cmd=${CAST:-cast}
config_api=${SAFE_CONFIG_URL:-https://safe-config.safe.global}

# `decode <script> <revert data>` prints the revert data as `Name(arg, ...)`.
decode() {
  local script=$1 data=$2 selector signature
  if [[ "${data}" == "0x" || -z "${data}" ]]; then
    echo "no revert data"
    return
  fi
  selector=${data:0:10}
  case "${selector}" in
    0x08c379a0) signature="Error(string)" ;;
    0x4e487b71) signature="Panic(uint256)" ;;
    *)
      signature=""
      local artifacts candidate
      artifacts="out/$(basename "${script}")"
      if [[ -d "${artifacts}" ]]; then
        while IFS= read -r candidate; do
          if [[ "$("${cast_cmd}" sig "${candidate}" 2>/dev/null)" == "${selector}" ]]; then
            signature=${candidate}
            break
          fi
        done < <(jq -r '
          def type: if (.type | startswith("tuple"))
            then "(" + ([.components[] | type] | join(",")) + ")" + (.type | ltrimstr("tuple"))
            else .type end;
          .abi[]? | select(.type == "error") | .name + "(" + ([.inputs[] | type] | join(",")) + ")"
        ' "${artifacts}"/*.json | sort -u)
      fi
      ;;
  esac
  local values
  if [[ -n "${signature}" ]] && values=$("${cast_cmd}" decode-error --sig "${signature}" "${data}" 2>/dev/null); then
    echo "${signature%%(*}($(paste -sd, - <<<"${values}" | sed 's/,/, /g'))"
  else
    echo "${data}"
  fi
}

# `stop_line <summary>` prints where authoring stopped and why, or nothing, and
# refuses a summary that does not say whether it stopped.
stop_line() {
  local stopped
  if ! stopped=$(jq -er '.stoppedAt | strings | select(test("[[:cntrl:]]") | not)' "$1"); then
    echo "The summary's stoppedAt is missing, not a string or holds a control character." >&2
    exit 1
  fi
  if [[ -n "${stopped}" ]]; then
    echo "Stopped at \`${stopped}\`: $(decode "${stopped}" "$(jq -r '.stopReason // empty' "$1")")"
  fi
}

if [[ $# -eq 2 && "$1" == "--stop-line" ]]; then
  stop_line "$2/summary.json"
  exit 0
fi
if [[ $# -ne 3 ]]; then
  echo "usage: $0 <network> <dir> <verb> | $0 --stop-line <dir>" >&2
  exit 2
fi
network=$1
dir=$2
verb=$3
summary="${dir}/summary.json"

chain_id=$(jq -r .chainId "${summary}")
safe=$(jq -r .safe "${summary}")
short_name=$("${curl_cmd}" -sS --proto "=https" --max-time 30 -A st0x.deploy \
  "${config_api}/api/v1/chains/${chain_id}/" | jq -r '.shortName // empty' || true)
stop=$(stop_line "${summary}")
unsignable=""

echo "### ${network} (chain ${chain_id}): ${verb}"
echo
commit=$(jq -r '.commit // empty' "${summary}")
rainix=$(jq -r '.rainix // empty' "${summary}")
if [[ -n "${commit}" ]]; then
  echo "Commit: \`${commit}\`."
  echo
fi
if [[ -n "${short_name}" ]]; then
  echo "Safe queue: https://app.safe.global/transactions/queue?safe=${short_name}:${safe}"
  echo
fi
parts=$(jq -e '.partNonces | arrays | length' "${summary}")
if [[ "${parts}" == "0" ]]; then
  if [[ -n "${stop}" ]]; then
    echo "${stop}"
    echo
    echo "Authoring stopped at the first pending script: nothing is proposed for this chain."
  else
    jq -r '"Nothing pending after the Safe'"'"'s queue (\(.queueNonces | length) queued from nonce \(.liveNonce))."' \
      "${summary}"
  fi
else
  jq -r '"| Nonce | SafeTxHash | Gas estimate (budget \(.txGasBudget)) | Migrations |", "| --- | --- | --- | --- |"' \
    "${summary}"
  for ((k = 0; k < parts; k++)); do
    # The list in the transaction's name, which `verify` checks and the title and the note show.
    migrations=$(jq -er '.meta.name | strings | sub("^[^:]*: "; "") | split("; ") | join("<br>")' \
      "${dir}/part-${k}.json")
    jq -r --argjson k "${k}" --arg migrations "${migrations}" \
      '"| \(.partNonces[$k]) | `\(.partSafeTxHashes[$k])` | \(.partGas[$k]) | \($migrations) |"' "${summary}"
  done
  if [[ -n "${stop}" ]]; then
    echo
    echo "${stop}"
    echo
    echo "The scripts from there on are not included: rerun once its condition clears. A fault in a script can stop" \
      "authoring as a refusal does, so these transactions are proposed only with \`allow_partial_at\` set to" \
      "\`${network}:$(jq -r .stoppedAt "${summary}")\`."
  fi
  if [[ -n "${commit}" && -z "${rainix}" ]]; then
    echo
    echo "This summary does not record the rainix revision that read the queue: do not sign these transactions" \
      "from it."
    unsignable=1
  elif [[ -n "${commit}" ]]; then
    out="out/pending-bundles/${chain_id}"
    echo
    echo "Before the first of these executes, check every one of them, from a clone of this repo:"
    echo
    echo "Set \`$(tr '[:lower:]' '[:upper:]' <<<"${network}")_RPC_URL\` (and \`SAFE_API_KEY\`, a read-only Safe API" \
      "key, if the keyless queue read is refused)."
    echo
    echo "1. \`git checkout ${commit}\`"
    echo "2. \`nix develop --command forge soldeer install\`"
    echo "3. \`nix develop --command forge build script\`"
    echo "4. \`unzip -o pending-bundles-${network}.zip -d out/pending-bundles\` (the run's artifact)"
    echo "5. \`nix develop github:rainlanguage/rainix/${rainix}#sol-shell -c rainix-static safe-queue ${network} ${safe}" \
      "out/safe-queue.json\`"
    echo "6. \`SAFE_QUEUE=out/safe-queue.json nix develop --command forge script script/ProposePendingBundles.sol" \
      "--rpc-url ${network} --sig 'verify(string)' ${out}\`"
    echo "7. Compare the device only with the \`SIGN THIS\` lines it logs."
    echo
    echo "A local \`run()\` rewrites \`${out}\`: unzip again after one. Do not use \`run-script\` on this" \
      "chain while these are queued: it reads the queue from another Safe service and can author a migration again."
  fi
fi
if [[ -f "${dir}/proposals.json" ]]; then
  echo
  # What a watcher checks offline: each signature recovers the proposer from
  # its SafeTxHash.
  jq -r 'if length > 0 then (first | "Proposed to Safe `\(.safe)` on chain \(.chainId) by `\(.proposer)`"
    + " from commit `\(.commit // "not recorded")` in \(.runUrl // "a run by hand"); each signature is the"
    + " proposer'"'"'s over its SafeTxHash.", "") else empty end' "${dir}/proposals.json"
  jq -r '"| Nonce | SafeTxHash | Proposal | Signature |", "| --- | --- | --- | --- |",
    (.[] | "| \(.nonce) | `\(.safeTxHash)` | \(if .state == "posting" then "state unknown" else .state end)"
      + " | `\(.signature)` |")' \
    "${dir}/proposals.json"
  # A refused proposal's note is not stored; one of another state may be.
  jq -r '.[] | select(.notesShortened == true and .state != "refused") | "", "The note of nonce \(.nonce) gives the"
    + " migration count, with the link to the run when it fits, instead of their list, which is longer than the 200"
    + " characters the Safe service takes; the Migrations column above lists them."' \
    "${dir}/proposals.json"
fi
echo
# The proposals record above still prints for a summary that cannot be signed
# from: those transactions are already in the Safe's queue.
if [[ -n "${unsignable}" ]]; then
  exit 1
fi
