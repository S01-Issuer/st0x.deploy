#!/bin/bash
# SPDX-License-Identifier: LicenseRef-DCL-1.0
# SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH

# Stands in for curl against the Safe config service (https://safe-config.test)
# in tests: answers with STUB_DIR/config.json.

set -euo pipefail

url=""
for arg in "$@"; do
  case "${arg}" in
    https://*) url=${arg} ;;
  esac
done

case "${url}" in
  "https://safe-config.test/api/v1/chains/"*) cat "${STUB_DIR}/config.json" ;;
  *) exit 22 ;;
esac
