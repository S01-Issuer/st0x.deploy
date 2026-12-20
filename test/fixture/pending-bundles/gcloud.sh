#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for gcloud in tests, logging its arguments to STUB_DIR/argv.log and
# to STUB_DIR/gcloud-credentials.log whether it got all five of the workflow's
# Google credential variables: "credentials" or "none".
# `auth print-access-token` prints STUB_DIR/token, or fails when
# STUB_DIR/token-exit exists. `pam grants create` keeps the justification in
# STUB_DIR/justification and prints a grant of the entitlement, naming its
# project as STUB_DIR/grant-project says when that exists: PAM may name it by
# its number where the entitlement names its id, or the other way round; it
# prints STUB_DIR/grant-name instead when that exists.
# `pam grants list` prints STUB_DIR/open-grants, nothing when it is missing.
# `beta pam grants withdraw` fails when STUB_DIR/withdraw-exit exists, and
# `pam grants revoke` when STUB_DIR/revoke-exit exists.
# `pam grants describe` prints the first state left in STUB_DIR/grant-states,
# one per line, ACTIVE when none is left, and drops it unless it is the last;
# it fails when STUB_DIR/grant-describe-exit exists. Once it prints ACTIVE,
# STUB_DIR/grant-active exists: the stand-in for curl answers the calls a grant
# allows only then.
# `describe`, `withdraw` and `revoke` fail, naming the grant they got, unless it
# is a grant of SAFE_PROPOSER_PAM_ENTITLEMENT named in full under it, so that a
# grant of the same entitlement id in another project is never reached.

set -euo pipefail

echo "gcloud $*" >>"${STUB_DIR}/argv.log"
if [[ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" && -n "${CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE:-}" \
  && -n "${GOOGLE_GHA_CREDS_PATH:-}" && -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" \
  && -n "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ]]; then
  echo credentials >>"${STUB_DIR}/gcloud-credentials.log"
else
  echo none >>"${STUB_DIR}/gcloud-credentials.log"
fi

# `addressed <grant>` fails unless <grant> is a grant under
# SAFE_PROPOSER_PAM_ENTITLEMENT.
addressed() {
  local id=${1#"${SAFE_PROPOSER_PAM_ENTITLEMENT}/grants/"}
  if [[ "${id}" == "$1" || ! "${id}" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "gcloud stand-in: $1 is not a grant under ${SAFE_PROPOSER_PAM_ENTITLEMENT}" >&2
    exit 4
  fi
}

case "${1:-} ${2:-} ${3:-}" in
  "auth print-access-token "*)
    if [[ -f "${STUB_DIR}/token-exit" ]]; then
      exit 1
    fi
    cat "${STUB_DIR}/token"
    ;;
  "pam grants create")
    entitlement=""
    for arg in "$@"; do
      case "${arg}" in
        --entitlement=*) entitlement=${arg#--entitlement=} ;;
        --justification=*) printf '%s' "${arg#--justification=}" >"${STUB_DIR}/justification" ;;
      esac
    done
    if [[ -f "${STUB_DIR}/grant-project" ]]; then
      entitlement="projects/$(cat "${STUB_DIR}/grant-project")/${entitlement#projects/*/}"
    fi
    if [[ -f "${STUB_DIR}/grant-name" ]]; then
      cat "${STUB_DIR}/grant-name"
    else
      echo "${entitlement}/grants/run-1"
    fi
    ;;
  "beta pam grants")
    if [[ "${4:-}" != "withdraw" ]]; then
      exit 1
    fi
    addressed "${5:-}"
    if [[ -f "${STUB_DIR}/withdraw-exit" ]]; then
      exit 1
    fi
    ;;
  "pam grants revoke")
    addressed "${4:-}"
    if [[ -f "${STUB_DIR}/revoke-exit" ]]; then
      exit 1
    fi
    ;;
  "pam grants list")
    cat "${STUB_DIR}/open-grants" 2>/dev/null || true
    ;;
  "pam grants describe")
    addressed "${4:-}"
    if [[ -f "${STUB_DIR}/grant-describe-exit" ]]; then
      exit 1
    fi
    state=ACTIVE
    if [[ -s "${STUB_DIR}/grant-states" ]]; then
      state=$(head -n 1 "${STUB_DIR}/grant-states")
      if [[ "$(wc -l <"${STUB_DIR}/grant-states")" -gt 1 ]]; then
        tail -n +2 "${STUB_DIR}/grant-states" >"${STUB_DIR}/grant-states.next"
        mv "${STUB_DIR}/grant-states.next" "${STUB_DIR}/grant-states"
      fi
    fi
    if [[ "${state}" == "ACTIVE" ]]; then
      touch "${STUB_DIR}/grant-active"
    fi
    echo "${state}"
    ;;
  *) exit 1 ;;
esac
