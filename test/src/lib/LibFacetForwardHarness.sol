// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibFacetForward} from "../../../src/lib/LibFacetForward.sol";

/// Raised only if `LibFacetForward.forward` returns to its caller.
error ForwardReturned();

/// @notice Has no selectors of its own, so every call reaches the fallback and
/// is forwarded to `FACET`.
contract LibFacetForwardHarness {
    address internal immutable FACET;

    // A test double storing the facet it is handed; a codeless facet is a case
    // under test.
    // forge-lint: disable-next-line(missing-zero-check)
    constructor(address facet) {
        FACET = facet;
    }

    fallback() external payable {
        LibFacetForward.forward(FACET);
        revert ForwardReturned();
    }
}
