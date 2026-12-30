#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Proposes to the Safe Queue Service the Safe transactions in <dir>, whoever
# authored them, in nonce order, signed by the proposer key, a Cloud KMS key
# version whose address must be registered as a delegate (a "proposer" in the
# Safe web app) of one of the Safe's owners. A delegate's signature proposes
# only: it is not a confirmation.
#
# Input: <dir>, under `out/`, holds one Safe Transaction Builder JSON per
# transaction, `part-<k>.json` from 0, whose `meta.name`, a required
# non-empty string, not only whitespace, is the proposal's note, and
# `summary.json`, with these fields, the part* lists holding one entry per
# transaction. It may hold others, which nothing here reads.
#   chainId, safe      the chain and its pinned token-owner Safe
#   liveNonce, liveHead  the Safe's nonce and the root line's head at authoring
#   queueNonces, queueSafeTxHashes  the Safe's queue at authoring
#   partNonces         consecutive, from the first nonce after that queue
#   partSafeTxHashes   the Safe's hash of each transaction at its nonce
#   partTo, partValue, partData, partOperation  each transaction's fields: its
#                      part file's calls as one Safe transaction, value 0
#   partGas            each transaction's gas estimate, as
#                      `LibPendingBundles.txGasEstimate` makes it; one below
#                      what its `partData` alone costs is refused
#   stoppedAt          the script authoring stopped at, "" when it did not stop;
#                      no control characters
#   stopReason         optional: that script's revert data, shown when the stop
#                      is refused
#   migrationParts     optional: each migration's transaction, for a short note
#   commit             optional: the commit it was authored at
# The author's script, AUTHOR_SCRIPT, has a `verify(string)` that takes <dir>
# with the queue at SAFE_QUEUE, and refuses unless it derives and executes the
# same transactions again, each within the limits below. While the Safe's nonce
# is liveNonce, it must refuse a partGas below the gas estimate it measures
# itself. `checkProposal(string)` of `script/SafeProposer.sol` holds every
# input, whoever authored it, to the live chain and to
# `LibPendingBundles.txGasBudget` (by partGas) and
# `LibPendingBundles.TX_DATA_LIMIT` (by partData), before a grant is asked for.
#
# Usage: script/propose-pending-bundles.sh
#          [--allow-partial-at <rpc-url-or-alias>:<script>]
#          [--verify-only | --verified --expect-digest <sha256>
#            [--check-only | --grant <grant>]]
#          <rpc-url-or-alias> <dir>
#        script/propose-pending-bundles.sh --request-grant <rpc-url-or-alias>:<dir>...
#        script/propose-pending-bundles.sh --withdraw-grant <grant>
#        script/propose-pending-bundles.sh --digest <dir>
#
# Without a mode flag one run verifies and then proposes; that is how to run it
# by hand. The workflow splits the run so that `verify`, which runs every
# pending script with `ffi` on, runs in a job without cloud credentials, and the
# signing job on another runner gets only files that job verified:
# --verify-only stops after `verify`, needs no key, and prints, as its last
# line, `Digest: <sha256>` over <dir>'s summary.json and part files, refusing if
# they changed while `verify` ran. --verified skips `verify`, refuses unless the same
# files in <dir> have the digest --expect-digest gives, and does the rest.
# --digest prints that digest of <dir> and does nothing else: no key, no
# network, no forge.
#
# The signed-in identity can hold one Privileged Access Manager grant at a
# time, so a run over several chains asks for one: --check-only, with
# --verified, stops after `checkProposal`, before anything reaches Google;
# --request-grant checks the key's address and asks for one grant naming every
# chain and `safeTxHash` given, waits for it and prints `Grant: <name>`; and
# --grant, with --verified, proposes one chain under that grant, refusing
# unless it is active, instead of asking for its own. --withdraw-grant then
# ends it, withdrawing it or, when that is refused, revoking it, so that no
# approval outlives the run; PAM_GRANT_FILE, when set,
# receives the grant's name as soon as PAM returns it and it is checked to be a
# grant of SAFE_PROPOSER_PAM_ENTITLEMENT.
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
# the summary was authored on, then runs the author's `verify(string)`, which
# re-authors and re-executes every proposal against the live chain and that
# queue. `verify` takes minutes, so it then reads the nonce and queue again,
# refuses again on any difference, and runs `checkProposal(string)` on that
# fresh read; only then does it turn to the key: it
# reads the KMS key version's public key and refuses unless its address is
# SAFE_PROPOSER_ADDRESS, requests a Privileged Access Manager grant naming the
# chain, the commit, the run and every `safeTxHash`, and waits for an approver.
# Once the grant is active it reads the Safe API key from Secret Manager, checks
# the proposer is a delegate, refuses unless <dir>'s files still have the
# digest `checkProposal` checked, has KMS sign every transaction and turns each DER
# signature into `r || s || v` with `SafeProposer`'s
# `proposerSignature(bytes32,bytes,address)`, which refuses one that does not
# recover the proposer; then it checks the files' digest again and reads the
# nonce and queue once more right before the first POST, refusing on any
# difference.
#
# What each process it starts gets: the Google credential variables (those the
# workflow's sign-in sets, and GitHub's ACTIONS_ID_TOKEN_REQUEST_*) are taken
# out of the environment at the start and handed to gcloud alone; curl gets the
# access token and the Safe API key through header files readable by this user
# only, never through an argument; the queue reader gets SAFE_API_KEY, the
# read-only key before the Safe API key is read from Secret Manager and that
# key after; forge, cast and everything else get none of them, nor the
# workflow's SAFE_API_READ_KEY. A process can
# still read the files of the job, the sign-in's credentials file included:
# hence --verify-only in a job without cloud credentials. This keeps the
# variables only from what this script starts: GitHub sets
# ACTIONS_ID_TOKEN_REQUEST_* in every step of a job with `id-token: write`, so
# the proposing job's dependency install and builds get them too, and running
# those before the sign-in keeps from them only its credentials file and the
# variables it sets.
#
# Each proposal is read back
# from the service after its POST, whatever the POST answered: one that reads
# back is proposed; one that does not is refused when the POST answered a 4xx
# other than 409, and of unknown state otherwise. It stops at the first proposal
# that is not accepted with a 201 and read back, so a later one is never
# proposed without the one before it, and records each proposal in
# <dir>/proposals.json as it goes: `posting` before its POST, so a run cancelled
# during a POST or its read-back still shows it, then `proposed`, `refused` or
# `unknown`.
#
# Each proposal's note, which the Safe web app shows with the transaction, is
# its Transaction Builder name. The service takes a note of at most 200
# characters; past that the note gives the name up to its first ": ", with the
# migration count when the summary has migrationParts, and PROPOSAL_ORIGIN_URL,
# or goes without the URL, cut to 200 characters, when that does not fit, and
# the record marks the proposal `notesShortened`.
#
# The queue is read with `rainix-static safe-queue`, the reader the author job
# runs, at the revision the workflow pins (RAINIX_SHA). The reads before the
# grant send it SAFE_API_KEY, a read-only key, when set; those after it send
# the Safe API key from Secret Manager.
#
# Environment, required to turn to the key: SAFE_PROPOSER_KMS_KEY
# (projects/<p>/locations/<l>/keyRings/<r>/cryptoKeys/<k>/cryptoKeyVersions/<n>),
# SAFE_PROPOSER_PAM_ENTITLEMENT (projects/<p>/locations/<l>/entitlements/<e>),
# SAFE_PROPOSER_ADDRESS (the address of that key) and SAFE_API_KEY_SECRET
# (projects/<p>/secrets/<s>, of which the latest version is read), with gcloud
# signed in as the identity the entitlement names. Optional: AUTHOR_SCRIPT (the
# script that authored <dir>, as script/<name>.sol, default
# script/ProposePendingBundles.sol), SAFE_PROPOSER_GRANT_SECONDS (1800 to 3600,
# default 1800), SAFE_API_KEY,
# SAFE_API_URL (default https://api.safe.global/queue), CURL, CAST, FORGE,
# GCLOUD and RAINIX_STATIC (default curl, cast, forge, gcloud and
# rainix-static), PROPOSAL_ORIGIN_URL (the run, stored with each proposal and
# named to the approvers), READ_BACK_DELAY (seconds between read-back attempts,
# default 5), and
# PAM_POLL_SECONDS, PAM_TIMEOUT_SECONDS and GRANT_PROPAGATION_DELAY (below).

set -euo pipefail
# A trace would print the access token and the Safe API key as they are
# written to their header files.
set +o xtrace

# The variables that let a process act as the signed-in identity, kept for
# gcloud and taken out of the environment of every other process, before the
# first one starts.
google_credentials=(GOOGLE_APPLICATION_CREDENTIALS CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE GOOGLE_GHA_CREDS_PATH
  ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN)
google_exports=()
for name in "${google_credentials[@]}"; do
  if [[ -n "${!name+set}" ]]; then
    google_exports+=("${name}=${!name}")
  fi
done
unset "${google_credentials[@]}"
# A read-only key for the queue reads before the grant, when set. The workflow
# passes it as SAFE_API_KEY from SAFE_API_READ_KEY, which goes too.
read_key=${SAFE_API_KEY:-}
unset SAFE_API_KEY SAFE_API_READ_KEY

usage() {
  echo "usage: $0 [--allow-partial-at <rpc-url-or-alias>:<script>]" \
    "[--verify-only | --verified --expect-digest <sha256> [--check-only | --grant <grant>]] <rpc-url-or-alias> <dir>" \
    "| $0 --request-grant <rpc-url-or-alias>:<dir>... | $0 --withdraw-grant <grant> | $0 --digest <dir>" >&2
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
api=${SAFE_API_URL:-https://api.safe.global/queue}
curl_cmd=${CURL:-curl}
cast_cmd=${CAST:-cast}
forge_cmd=${FORGE:-forge}
gcloud_cmd=${GCLOUD:-gcloud}
rainix_static=${RAINIX_STATIC:-rainix-static}
author_script=${AUTHOR_SCRIPT:-script/ProposePendingBundles.sol}
proposer_script=script/SafeProposer.sol
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
# A run by hand ends the grant it asked for when it ends, whatever the
# outcome; the workflow does that in a step of its own.
withdraw_on_exit=""
cleanup() {
  if [[ -n "${withdraw_on_exit}" && -n "${grant}" ]]; then
    pam_withdraw
  fi
  rm -rf "${work}"
}
trap cleanup EXIT
headers="${work}/headers"
grant=""

# `settings` refuses a run that would turn to the key while one of its
# settings is missing or malformed, naming it, before anything is read.
settings() {
  setting SAFE_PROPOSER_KMS_KEY \
    '^projects/[a-z0-9-]+/locations/[a-z0-9-]+/keyRings/[A-Za-z0-9_-]+/cryptoKeys/[A-Za-z0-9_-]+/cryptoKeyVersions/[0-9]+$' \
    'the resource name of a KMS key version'
  setting SAFE_PROPOSER_PAM_ENTITLEMENT '^projects/[a-z0-9-]+/locations/[a-z0-9-]+/entitlements/[a-z0-9-]+$' \
    'the resource name of a PAM entitlement'
  setting SAFE_PROPOSER_ADDRESS '^0x[0-9a-fA-F]{40}$' 'an address'
  setting SAFE_API_KEY_SECRET '^projects/[a-z0-9-]+/secrets/[A-Za-z0-9_-]+$' 'the resource name of a Secret Manager secret'
  # The shortest grant PAM gives is 1800s; the entitlement's longest is 3600s.
  grant_seconds=${SAFE_PROPOSER_GRANT_SECONDS:-1800}
  if [[ ! "${grant_seconds}" =~ ^[0-9]+$ ]] || ((grant_seconds < 1800 || grant_seconds > 3600)); then
    echo "SAFE_PROPOSER_GRANT_SECONDS is not between 1800 and 3600: nothing proposed." >&2
    exit 1
  fi
  kms_key_version=${SAFE_PROPOSER_KMS_KEY:-}
  pam_entitlement=${SAFE_PROPOSER_PAM_ENTITLEMENT:-}
  safe_api_key_secret=${SAFE_API_KEY_SECRET:-}
}

# `setting <name> <pattern> <format>` refuses a setting that is unset or does
# not match <pattern>, naming it, before anything is read from the network.
setting() {
  if [[ -z "${!1:-}" ]]; then
    echo "$1 is not set: nothing proposed. Set it to $3." >&2
    exit 1
  fi
  if [[ ! "${!1}" =~ $2 ]]; then
    echo "$1 is not $3: nothing proposed." >&2
    exit 1
  fi
}
# `gcloud_run [arg...]` runs gcloud with the Google credentials, exported in a
# subshell so that their values never pass through an argument.
gcloud_run() {
  (
    if [[ ${#google_exports[@]} -gt 0 ]]; then
      export "${google_exports[@]}"
    fi
    exec "${gcloud_cmd}" "$@"
  )
}

# `returned <sig> [arg...]` prints what `SafeProposer`'s <sig> returns. Its
# output is printed only on failure.
returned() {
  local out value
  if ! out=$(
    cd "${here}/.." || exit 1
    "${forge_cmd}" script "${proposer_script}" --sig "$@" 2>&1
  ); then
    echo "${out}" >&2
    echo "$1 refused: nothing proposed." >&2
    return 1
  fi
  value=$(awk '/^== Return ==$/ { found = 1; next } found && /^0: / { print $3; exit }' <<<"${out}")
  if [[ -z "${value}" ]]; then
    echo "forge returned nothing for $1: nothing proposed." >&2
    return 1
  fi
  echo "${value}"
}

# The proposer's side in Google Cloud. The proposer key is a Cloud KMS
# EC_SIGN_SECP256K1_SHA256 key version; the signed-in identity reads its public
# key, requests a Privileged Access Manager grant and waits for an approver, and
# only while the grant is active reads the Safe API key from Secret Manager and
# has KMS sign each `safeTxHash`. gcloud gets the access token and the grant,
# curl calls the REST APIs. The access token and the Safe API key go into header
# files readable by this user only, never into an argument, the output or an
# error message.

# `google_token` writes a fresh access token of the signed-in identity to
# ${work}/google-headers. A token lasts an hour and the wait for an approver
# can be longer, so it is fetched again once the grant is active.
google_token() {
  local token
  if ! token=$(gcloud_run auth print-access-token 2>/dev/null) || [[ ! "${token}" =~ ^[A-Za-z0-9._~+/=-]+$ ]]; then
    echo "Could not get a Google access token for the signed-in identity: nothing proposed." >&2
    exit 1
  fi
  (
    umask 077
    printf 'Accept: application/json\nContent-Type: application/json\nAuthorization: Bearer %s\n' \
      "${token}" >"${work}/google-headers"
  )
}

# `google <method> <url> [body]` prints the HTTP status of a Google API call,
# 000 when curl fails; the body is in ${work}/google.json.
google() {
  local args=(-sS --proto "=https" --connect-timeout 15 --max-time 60 -A st0x.deploy -H "@${work}/google-headers"
    -o "${work}/google.json" -w '%{http_code}' -X "$1")
  local status
  if [[ $# -eq 3 ]]; then
    args+=(--data-binary "@$3")
  fi
  rm -f "${work}/google.json"
  status=$("${curl_cmd}" "${args[@]}" "$2" 2>/dev/null) || true
  printf '%s' "${status:-000}"
}

# The tries of a call to KMS or Secret Manager under the active grant: the first
# and 30 more, GRANT_PROPAGATION_DELAY seconds apart (default 10), five minutes
# in all, as a grant's conditioned bindings can take that long to propagate.
readonly GRANT_PROPAGATION_TRIES=31
# The tries of such a call that fails in transit or with a 429 or a 5xx.
readonly TRANSIENT_TRIES=3

# `google_granted <method> <url> [body]` is `google` for KMS and Secret Manager
# under the active grant: its access reaches each service a little after the
# grant turns active, so a 403 (PERMISSION_DENIED) is tried again,
# GRANT_PROPAGATION_TRIES times in all, and a failure in transit, a 429 or a
# 5xx TRANSIENT_TRIES times, GRANT_PROPAGATION_DELAY seconds apart. Each call is
# a read or a signature, which changes nothing when made twice.
google_granted() {
  local denied=0 transient=0 status
  while true; do
    status=$(google "$@")
    case "${status}" in
      403)
        denied=$((denied + 1))
        if [[ "${denied}" -ge "${GRANT_PROPAGATION_TRIES}" ]]; then
          break
        fi
        ;;
      000 | 429 | 5??)
        transient=$((transient + 1))
        if [[ "${transient}" -ge "${TRANSIENT_TRIES}" ]]; then
          break
        fi
        ;;
      *) break ;;
    esac
    sleep "${GRANT_PROPAGATION_DELAY:-10}"
  done
  printf '%s' "${status}"
}

# `still_denied <status> <binding>` names, after a 403 that outlasted the
# propagation window, the binding condition to check.
still_denied() {
  if [[ "$1" == "403" ]]; then
    echo "Still refused after five minutes of retries: check $2." >&2
  fi
}

# `base64_to_hex` prints the bytes of the base64 on stdin as hex.
base64_to_hex() {
  base64 -d | od -An -v -tx1 | tr -d ' \n'
}

# `kms_public_key` sets public_key to the hex of the DER SubjectPublicKeyInfo
# in the PEM of the key version, after checking it is the configured version of
# an EC_SIGN_SECP256K1_SHA256 key.
kms_public_key() {
  local status
  status=$(google GET "https://cloudkms.googleapis.com/v1/${kms_key_version}/publicKey")
  if [[ "${status}" != "200" ]] || ! jq -e --arg name "${kms_key_version}" '
    .name == $name and .algorithm == "EC_SIGN_SECP256K1_SHA256" and (.pem | type == "string")
  ' "${work}/google.json" >/dev/null; then
    echo "Could not read an EC_SIGN_SECP256K1_SHA256 public key at SAFE_PROPOSER_KMS_KEY (HTTP ${status}):" \
      "nothing requested or proposed." >&2
    exit 1
  fi
  if ! public_key=$(jq -r .pem "${work}/google.json" | sed '/^-----/d' | tr -d ' \r\n' | base64_to_hex) \
    || [[ -z "${public_key}" ]]; then
    echo "The PEM at SAFE_PROPOSER_KMS_KEY is not base64: nothing requested or proposed." >&2
    exit 1
  fi
}

# `pam_justification <rpc>:<dir>...` prints what the approvers read before
# they approve: the commit and the run, then one line per transaction with its
# network, nonce and `safeTxHash`. ASCII only. PAM documents no limit on its
# length, so none is enforced. Each pair is split at its last colon, as a URL
# holds colons and a directory here does not.
pam_justification() {
  local pair network
  printf 'st0x.deploy: approve only if the run lists each safeTxHash below.\nCommit: %s\nRun: %s\n' \
    "$(jq -r '.commit // "not recorded"' "${1##*:}/summary.json")" \
    "${PROPOSAL_ORIGIN_URL:-run by hand}"
  for pair in "$@"; do
    network=${pair%:*}
    if [[ ! "${network}" =~ ^[a-z0-9-]+$ ]]; then
      # A URL given by hand can hold an RPC key: it is named by the chain id.
      network=""
    fi
    jq -r --arg network "${network}" '(if $network == "" then "chain \(.chainId)" else $network end) as $chain
      | [.partNonces, .partSafeTxHashes] | transpose[] | "\($chain) nonce \(.[0]) \(.[1])"' "${pair##*:}/summary.json"
  done
}

# `pam_request <rpc>:<dir>...` requests one grant of
# SAFE_PROPOSER_PAM_ENTITLEMENT for SAFE_PROPOSER_GRANT_SECONDS (default 1800,
# PAM's shortest) for every chain given, and sets grant to the grant its own
# request returns, named under SAFE_PROPOSER_PAM_ENTITLEMENT: it is the only
# grant the run uses. A grant binds the
# signed-in identity, not a run, which can hold one open grant and cannot end
# it, so a grant already open, approved or awaiting approval, is another run's:
# it is named with what the operator does, and nothing is requested or signed.
pam_request() {
  local justification open created
  if ! open=$(gcloud_run pam grants list --entitlement="${pam_entitlement}" --format='value(name,state)'); then
    echo "Could not list the grants of SAFE_PROPOSER_PAM_ENTITLEMENT: nothing requested or proposed." >&2
    exit 1
  fi
  open=$(awk '$2 ~ /^(ACTIVE|ACTIVATING|APPROVAL_AWAITED|SCHEDULED|REVOKING|WITHDRAWING)$/ { print $1 " (" $2 ")"; exit }' <<<"${open}")
  if [[ -n "${open}" ]]; then
    echo "A grant of ${pam_entitlement} that this run did not request is already open: ${open}." >&2
    case "${open}" in
      *"(APPROVAL_AWAITED)")
        echo "An approver denies it (Security > Privileged Access Manager > Grants), then dispatch again." >&2
        ;;
      *"(REVOKING)" | *"(WITHDRAWING)")
        echo "It is ending: wait a moment, then dispatch again." >&2
        ;;
      *)
        echo "Wait until it ends at its duration, or have an approver revoke it (Security > Privileged Access" \
          "Manager > Grants), then dispatch again." >&2
        ;;
    esac
    echo "Nothing requested, signed or proposed." >&2
    exit 1
  fi
  justification=$(pam_justification "$@" | LC_ALL=C tr -cd '\11\12\40-\176')
  echo "Requesting a grant of ${pam_entitlement}; the approvers read:"
  echo "${justification}"
  if ! created=$(gcloud_run pam grants create --entitlement="${pam_entitlement}" \
    --requested-duration="${grant_seconds}s" \
    --justification="${justification}" --format='value(name)'); then
    echo "Could not request a grant of SAFE_PROPOSER_PAM_ENTITLEMENT: nothing proposed." >&2
    exit 1
  fi
  # A name that is not of the entitlement is neither used, nor recorded, nor
  # ended: the script acts on a grant of the entitlement only, by hand as in
  # the workflow.
  if ! own_grant "${created}"; then
    echo "Could not request a grant of SAFE_PROPOSER_PAM_ENTITLEMENT: PAM returned '${created}', which this run" \
      "does not end. Nothing proposed." >&2
    exit 1
  fi
  # Recorded as soon as it is checked, so that a step after a cancelled or
  # refused run can withdraw this grant, and only it.
  if [[ -n "${PAM_GRANT_FILE:-}" ]]; then
    printf '%s\n' "${grant}" >"${PAM_GRANT_FILE}"
  fi
}

# `own_grant <grant>` succeeds when <grant> is a grant of
# SAFE_PROPOSER_PAM_ENTITLEMENT's location and entitlement id, and sets grant
# to that grant ID under SAFE_PROPOSER_PAM_ENTITLEMENT; otherwise it fails and leaves
# grant as it is. PAM names a project by its id or its number, whichever the
# entitlement holds, so the project is not compared, and it is never used
# either: every gcloud call names the grant under SAFE_PROPOSER_PAM_ENTITLEMENT,
# so none reaches a grant of the same entitlement id in another project.
own_grant() {
  [[ "$1" =~ ^projects/[^/]+/(locations/[^/]+/entitlements/[^/]+)/grants/([A-Za-z0-9_-]+)$ ]] \
    && [[ "${BASH_REMATCH[1]}" == "${SAFE_PROPOSER_PAM_ENTITLEMENT#projects/*/}" ]] \
    && grant="${SAFE_PROPOSER_PAM_ENTITLEMENT}/grants/${BASH_REMATCH[2]}"
}

# `pam_withdraw` ends the grant this run requested, by its name under
# SAFE_PROPOSER_PAM_ENTITLEMENT, so that no approval outlives the run: it
# withdraws it, right for a pending grant, and, when that is refused, as withdrawing an active grant is a Preview feature,
# revokes it, unless it is already ending or ended. PAM ends a grant
# asynchronously. Once that started, PAM_GRANT_FILE is emptied, so the
# workflow's last step does not end it again. Both refused is said, and is not
# a failure.
pam_withdraw() {
  local state message
  if gcloud_run beta pam grants withdraw "${grant}" >/dev/null; then
    echo "Withdrawal started for the grant ${grant}."
  elif state=$(gcloud_run pam grants describe "${grant}" --format='value(state)') \
    && [[ "${state}" =~ ^(WITHDRAWING|WITHDRAWN|REVOKING|REVOKED|DENIED|EXPIRED|ENDED|ACTIVATION_FAILED)$ ]]; then
    echo "The grant ${grant} is already ${state}: nothing to withdraw."
    return 0
  elif gcloud_run pam grants revoke "${grant}" --reason="st0x.deploy: the run that requested it ended" \
    --quiet >/dev/null; then
    echo "Revocation started for the grant ${grant}."
  else
    message="Could not withdraw or revoke the grant ${grant}: an approver can revoke it, or it expires at its duration."
    # Not a failure, so in a workflow run also a warning and a line of the
    # job summary, which a green run would otherwise hide.
    if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
      echo "::warning title=Grant still open::${message}"
      if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
        printf '**Grant still open:** %s\n' "${message}" >>"${GITHUB_STEP_SUMMARY}"
      fi
    fi
    echo "${message}" >&2
    return 0
  fi
  if [[ -n "${PAM_GRANT_FILE:-}" ]]; then
    : >"${PAM_GRANT_FILE}"
  fi
}

# `pam_await` returns once the grant is ACTIVE, polling every PAM_POLL_SECONDS
# (default 30) for at most PAM_TIMEOUT_SECONDS (default 14400, four hours).
# A grant denied, expired, ending, revoked, ended, withdrawn or failed, a state
# it does not know, a wait past the timeout and ten failed lookups in a row each
# stop the run. On a timeout it withdraws the grant; a run cancelled while it waits
# leaves that to the workflow's withdrawing step (--withdraw-grant).
pam_await() {
  local timeout=${PAM_TIMEOUT_SECONDS:-14400} state errors=0
  local deadline=$((SECONDS + timeout))
  echo "Waiting up to $((timeout / 60)) min for an approver to approve ${grant}."
  while true; do
    if state=$(gcloud_run pam grants describe "${grant}" --format='value(state)'); then
      errors=0
    else
      errors=$((errors + 1))
      if [[ "${errors}" -ge 10 ]]; then
        echo "Could not read the grant ${grant} ${errors} times in a row: nothing proposed." >&2
        exit 1
      fi
      state=""
    fi
    case "${state}" in
      ACTIVE)
        echo "The grant ${grant} is active."
        return 0
        ;;
      DENIED)
        echo "An approver denied the grant ${grant}: nothing proposed." >&2
        exit 1
        ;;
      EXPIRED)
        echo "The grant ${grant} expired before an approver approved it: nothing proposed." >&2
        exit 1
        ;;
      REVOKED)
        echo "An approver revoked the grant ${grant}: nothing proposed." >&2
        exit 1
        ;;
      ENDED)
        echo "The grant ${grant} ended at its duration: nothing proposed." >&2
        exit 1
        ;;
      WITHDRAWN)
        echo "The grant ${grant} was withdrawn: nothing proposed." >&2
        exit 1
        ;;
      ACTIVATION_FAILED)
        echo "PAM could not activate the grant ${grant}: nothing proposed." >&2
        exit 1
        ;;
      REVOKING | WITHDRAWING)
        echo "The grant ${grant} is ending (${state}): nothing proposed." >&2
        exit 1
        ;;
      APPROVAL_AWAITED | SCHEDULED | ACTIVATING | "") ;;
      *)
        echo "The grant ${grant} is in a state this script does not know, ${state}: nothing proposed." >&2
        exit 1
        ;;
    esac
    if [[ "${SECONDS}" -ge "${deadline}" ]]; then
      echo "No approval of the grant ${grant} within $((timeout / 60)) min: nothing proposed." >&2
      pam_withdraw
      withdraw_on_exit=""
      exit 1
    fi
    sleep "${PAM_POLL_SECONDS:-30}"
  done
}

# `safe_api_key_headers` reads the Safe API key, the latest version of
# SAFE_API_KEY_SECRET, with
# the granted identity and writes the Safe service's headers to ${headers}.
safe_api_key_headers() {
  local status key
  status=$(google_granted GET "https://secretmanager.googleapis.com/v1/${safe_api_key_secret}/versions/latest:access")
  if [[ "${status}" != "200" ]] || ! key=$(jq -er '.payload.data' "${work}/google.json" | base64 -d) \
    || [[ ! "${key}" =~ ^[[:graph:]]+$ ]]; then
    rm -f "${work}/google.json"
    echo "Could not read a Safe API key from SAFE_API_KEY_SECRET (HTTP ${status}): nothing proposed." >&2
    still_denied "${status}" "the Secret Manager binding's condition, which names the project by its number"
    exit 1
  fi
  rm -f "${work}/google.json"
  (
    umask 077
    printf 'Accept: application/json\nContent-Type: application/json\nAuthorization: Bearer %s\n' \
      "${key}" >"${headers}"
  )
}

# `kms_sign <hash>` sets der to the hex of the DER signature KMS makes of the
# 32 bytes of <hash> under the grant: the hash is the digest, not hashed again.
kms_sign() {
  local status digest escaped="" i
  if [[ ! "$1" =~ ^0x[0-9a-fA-F]{64}$ ]]; then
    echo "Not a 32-byte hash: $1. Nothing proposed." >&2
    exit 1
  fi
  for ((i = 2; i < 66; i += 2)); do
    escaped+="\\x${1:i:2}"
  done
  digest=$(printf '%b' "${escaped}" | base64 | tr -d '\n')
  printf '{"digest":{"sha256":"%s"}}' "${digest}" >"${work}/sign.json"
  status=$(google_granted POST "https://cloudkms.googleapis.com/v1/${kms_key_version}:asymmetricSign" \
    "${work}/sign.json")
  if [[ "${status}" != "200" ]] || ! jq -e --arg name "${kms_key_version}" '
    .name == $name and (.signature | type == "string")
  ' "${work}/google.json" >/dev/null; then
    echo "KMS did not sign $1 (HTTP ${status}): nothing proposed." >&2
    still_denied "${status}" "the KMS binding's condition, which names the project by its id"
    exit 1
  fi
  der=$(jq -r .signature "${work}/google.json" | base64_to_hex)
}

# `pam_active` refuses unless the grant given with --grant, one of
# SAFE_PROPOSER_PAM_ENTITLEMENT, is ACTIVE.
pam_active() {
  local state
  if ! own_grant "${grant}"; then
    echo "--grant is not a grant of SAFE_PROPOSER_PAM_ENTITLEMENT: nothing proposed." >&2
    exit 1
  fi
  if ! state=$(gcloud_run pam grants describe "${grant}" --format='value(state)') || [[ "${state}" != "ACTIVE" ]]; then
    echo "The grant ${grant} is ${state:-unreadable}, not active: nothing proposed." >&2
    exit 1
  fi
}

# `check_proposer` sets proposer to the KMS key version's address, refusing
# unless it is SAFE_PROPOSER_ADDRESS: checked before any grant is asked for, so
# approvers are never asked to let another key sign, and again before signing.
check_proposer() {
  google_token
  kms_public_key
  if ! proposer=$(returned 'proposerAddress(bytes,address)' "0x${public_key}" "${SAFE_PROPOSER_ADDRESS}"); then
    echo "SafeProposer refused the KMS public key for SAFE_PROPOSER_ADDRESS (forge's error is above): nothing" \
      "requested or proposed." >&2
    exit 1
  fi
}


# `--withdraw-grant <grant>` withdraws a grant of SAFE_PROPOSER_PAM_ENTITLEMENT
# that this run requested, and fails only when <grant> is not one.
if [[ "${1:-}" == "--withdraw-grant" ]]; then
  if [[ $# -ne 2 ]]; then
    usage
  fi
  setting SAFE_PROPOSER_PAM_ENTITLEMENT '^projects/[a-z0-9-]+/locations/[a-z0-9-]+/entitlements/[a-z0-9-]+$' \
    'the resource name of a PAM entitlement'
  if ! own_grant "$2"; then
    echo "$2 is not a grant of SAFE_PROPOSER_PAM_ENTITLEMENT: nothing withdrawn." >&2
    exit 1
  fi
  pam_withdraw
  exit 0
fi

# `--request-grant <rpc>:<dir>...` checks the key's address, requests one
# grant for every chain given and waits for it, printing `Grant: <name>` last.
if [[ "${1:-}" == "--request-grant" ]]; then
  if [[ $# -lt 2 ]]; then
    usage
  fi
  for pair in "${@:2}"; do
    if [[ "${pair}" != *:* || ! -f "${pair##*:}/summary.json" ]]; then
      usage
    fi
  done
  settings
  check_proposer
  pam_request "${@:2}"
  pam_await
  echo "Grant: ${grant}"
  exit 0
fi
allow_partial_at=""
expected_digest=""
check_only=""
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
    --grant)
      if [[ $# -lt 2 || -z "$2" ]]; then
        usage
      fi
      grant=$2
      shift
      ;;
    --check-only)
      check_only=1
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
if [[ (-n "${check_only}" || -n "${grant}") && "${mode}" != "verified" || -n "${check_only}" && -n "${grant}" ]]; then
  usage
fi
if [[ "${mode}" == "verified" && ! "${expected_digest}" =~ ^[0-9a-f]{64}$ ]]; then
  echo "--verified needs --expect-digest with the sha256 --verify-only printed for <dir>: nothing proposed." >&2
  exit 1
fi
# Forge exits 0 on an option such as `--help`, which would pass for a `verify`.
if [[ ! "${author_script}" =~ ^script/[A-Za-z0-9_.-]+\.sol$ ]]; then
  echo "AUTHOR_SCRIPT is not script/<name>.sol: ${author_script}. Nothing proposed." >&2
  exit 1
fi
rpc=$1
# Absolute, as the forge runs below start from the repo root.
dir=$(cd "$2" && pwd)
summary="${dir}/summary.json"

chain_id=$(jq -r .chainId "${summary}")
safe=$(jq -r .safe "${summary}")
# A malformed list must not read as nothing to propose.
if ! parts=$(jq -e '.partNonces | arrays | length' "${summary}"); then
  echo "The summary's partNonces is missing or not an array: nothing proposed." >&2
  exit 1
fi
# A missing stop must not read as none: the transactions could be a part only.
# Nor must a newline, which the command substitution would strip.
if ! stopped=$(jq -er '.stoppedAt | strings | select(test("[[:cntrl:]]") | not)' "${summary}"); then
  echo "The summary's stoppedAt is missing, not a string or holds a control character (\"\" when authoring did not" \
    "stop): nothing proposed." >&2
  exit 1
fi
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

# The names are read again as notes only after an approver has granted access.
for ((k = 0; k < parts; k++)); do
  if ! jq -e '.meta.name | strings | test("\\S")' "${dir}/part-${k}.json" >/dev/null; then
    echo "The meta.name of part-${k}.json is missing, not a string or blank: nothing proposed." >&2
    exit 1
  fi
done

verified_digest=$(digest "${dir}")
if [[ "${mode}" == "verified" && "${verified_digest}" != "${expected_digest}" ]]; then
  echo "The summary and part files in ${dir} are not the ones verified: digest ${verified_digest}, expected" \
    "${expected_digest}. Nothing proposed." >&2
  exit 1
fi
if [[ "${mode}" != "verify-only" && -z "${check_only}" ]]; then
  settings
fi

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
  if ! SAFE_API_KEY=${queue_key} SAFE_API_URL="${api}" "${rainix_static}" safe-queue "${rpc}" "${safe}" "$1"; then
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

# `check <script> <sig> <queue>` runs <script>'s <sig> on <dir> with the queue
# in <queue>, without the Google credentials or any Safe API key.
check() {
  if ! (cd "${here}/.." && SAFE_QUEUE="$3" "${forge_cmd}" script \
    "$1" --sig "$2" "${dir}" --rpc-url "${rpc}" --no-storage-caching); then
    echo "$2 refused the transactions in ${dir}: nothing proposed." >&2
    exit 1
  fi
}

# Cleared before the first read, so a run that stops early never shows the
# proposals of an earlier run as its own.
proposals="${dir}/proposals.json"
if [[ "${mode}" != "verify-only" && -z "${check_only}" ]]; then
  echo '[]' >"${proposals}"
fi

# Until the grant, the queue is read with the read-only key, if any.
queue_key=${read_key}

# forge reads the queue only under `out/`, as the summary's directory is.
if [[ "${mode}" != "verified" ]]; then
  read_live_queue "${dir}/safe-queue-verify.json"
  check "${author_script}" 'verify(string)' "${dir}/safe-queue-verify.json"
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
check "${proposer_script}" 'checkProposal(string)' "${dir}/safe-queue-live.json"

if [[ -n "${check_only}" ]]; then
  echo "Checked the transactions in ${dir} on the live chain; propose them under one grant with --grant."
  exit 0
fi
check_proposer
if [[ -n "${grant}" ]]; then
  pam_active
else
  withdraw_on_exit=1
  pam_request "${rpc}:${dir}"
  pam_await
fi
google_token
safe_api_key_headers
queue_key=$(sed -n 's/^Authorization: Bearer //p' "${headers}")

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

# `record <k> <signature> <shortened>` adds the checked summary's proposal <k>
# to <dir>/proposals.json as `posting`. Each entry is what a watcher checks
# offline that this proposer made the proposal: the chain, the Safe, the nonce,
# the `safeTxHash`, the proposer and its signature of that hash, with the commit
# and the run; and whether its note lost the list of its migrations.
record() {
  jq --argjson k "$1" --arg signature "$2" --argjson shortened "$3" --arg proposer "${proposer}" \
    --arg runUrl "${PROPOSAL_ORIGIN_URL:-}" --slurpfile summary "${checked}" '
    . + [$summary[0] | {
      chainId: .chainId, safe: .safe, nonce: .partNonces[$k], safeTxHash: .partSafeTxHashes[$k],
      proposer: $proposer, signature: $signature, commit: (.commit // null),
      runUrl: (if $runUrl == "" then null else $runUrl end), notesShortened: $shortened, state: "posting"
    }]
  ' "${proposals}" >"${work}/proposals.json"
  mv "${work}/proposals.json" "${proposals}"
}

# `settle <state>` sets the state of the last proposal in <dir>/proposals.json.
settle() {
  jq --arg state "$1" '.[-1].state = $state' "${proposals}" >"${work}/proposals.json"
  mv "${work}/proposals.json" "${proposals}"
}

# `field <name> <k>` prints the checked summary's <name>[k].
field() {
  jq -r --argjson k "$2" ".$1[\$k]" "${checked}"
}

# `unchanged` refuses unless the summary and part files in <dir> still have the
# digest of the files `checkProposal` checked: the wait for an approver can
# take hours, and the proposals are taken from the summary after it.
unchanged() {
  if [[ "$(digest "${dir}")" != "${verified_digest}" ]]; then
    echo "The summary or a part file in ${dir} changed since checkProposal: they are not the ones checked." \
      "Nothing proposed." >&2
    exit 1
  fi
}

# Every proposal is signed, and its signature recovered to the proposer, before
# the first POST, so the nonce and queue are read for the last time right
# before it, as are the files. The summary the proposals are built, recorded
# and read back from is a copy taken between the two digest checks around
# signing, so no read of it comes after the last check.
unchanged
checked="${work}/summary.json"
cp "${summary}" "${checked}"
zero=0x0000000000000000000000000000000000000000
signatures=()
shortened=()
for ((k = 0; k < parts; k++)); do
  hash=$(field partSafeTxHashes "${k}")
  kms_sign "${hash}"
  if ! signature=$(returned 'proposerSignature(bytes32,bytes,address)' "${hash}" "0x${der}" "${proposer}"); then
    echo "SafeProposer refused the KMS signature of ${hash} for the proposer ${proposer} (forge's error is above):" \
      "nothing proposed." >&2
    exit 1
  fi
  signatures+=("${signature}")
  # The note is the transaction's name in the part file `verify` checked, or,
  # past the service's 200 characters, the first shorter form that fits: the
  # name up to its first ": ", then the migration count, if known.
  name=$(jq -er '.meta.name | strings' "${dir}/part-${k}.json")
  notes=$(jq -rn --arg name "${name}" \
    --argjson count "$(jq --argjson k "${k}" '.migrationParts | arrays // null
      | if . == null then null else map(select(. == $k)) | length end' "${checked}")" \
    --arg url "${PROPOSAL_ORIGIN_URL:-}" '
    ($name | split(": ")[0])
      + (if $count == null then "" else ": \($count) migration\(if $count == 1 then "" else "s" end)" end) as $short
    | [$name, (if $url == "" then empty else "\($short), listed at \($url)" end), $short, $short[:200]]
    | map(select(length <= 200)) | first')
  if [[ "${notes}" == "${name}" ]]; then
    shortened+=(false)
  else
    shortened+=(true)
  fi
  # The proposal is the summary's fields that `checkProposal` checked, the Safe
  # hashing them to the summary's hash, taken from the checked copy itself: the
  # data never passes through a command argument, which Linux caps at 128 KiB.
  jq --argjson k "${k}" --arg signature "${signature}" --arg zero "${zero}" \
    --arg notes "${notes}" --arg originUrl "${PROPOSAL_ORIGIN_URL:-}" '
    {
      chainId: .chainId, safe: .safe, to: .partTo[$k], value: 0, data: .partData[$k],
      operation: .partOperation[$k], safeTxGas: 0, baseGas: 0, gasPrice: 0, gasToken: $zero,
      refundReceiver: $zero, nonce: .partNonces[$k], signatures: [$signature], originName: "st0x.deploy",
      notes: $notes
    } + (if $originUrl == "" then {} else {originUrl: $originUrl} end)
  ' "${checked}" >"${work}/proposal-${k}.json"
done
unchanged
read_live_queue "${dir}/safe-queue-post.json"

for ((k = 0; k < parts; k++)); do
  nonce=$(field partNonces "${k}")
  hash=$(field partSafeTxHashes "${k}")
  record "${k}" "${signatures[k]}" "${shortened[k]}"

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
