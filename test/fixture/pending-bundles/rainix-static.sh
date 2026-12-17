#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for `rainix-static safe-queue <rpc> <safe> <out>` in tests: writes
# STUB_DIR/queue.json, already in the reader's format, to <out>, or fails with
# the status in STUB_DIR/queue-exit when that exists. Its arguments are logged
# to STUB_DIR/argv.log, and each read to STUB_DIR/queue-reads.log, with whether
# SAFE_API_KEY was in its environment (" key" at the end of the line).

set -euo pipefail

echo "rainix-static $*" >>"${STUB_DIR}/argv.log"
if [[ "$1" != "safe-queue" || $# -ne 4 ]]; then
  exit 2
fi
echo "safe-queue $3${SAFE_API_KEY:+ key}" >>"${STUB_DIR}/queue-reads.log"
if [[ -f "${STUB_DIR}/queue-exit" ]]; then
  echo "safe-queue: refused" >&2
  exit "$(cat "${STUB_DIR}/queue-exit")"
fi
cp "${STUB_DIR}/queue.json" "$4"
