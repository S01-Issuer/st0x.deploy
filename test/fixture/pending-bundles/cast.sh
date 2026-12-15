#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for cast's chain reads in tests: the chain id and the Safe's nonce
# come from STUB_DIR/chain-id and STUB_DIR/nonce. `sig` and `decode-error` run
# the real cast.

set -euo pipefail

case "$1" in
  chain-id) cat "${STUB_DIR}/chain-id" ;;
  call)
    case "$3" in
      'nonce()(uint256)') cat "${STUB_DIR}/nonce" ;;
      *) exit 1 ;;
    esac
    ;;
  sig | decode-error) exec cast "$@" ;;
  *) exit 1 ;;
esac
