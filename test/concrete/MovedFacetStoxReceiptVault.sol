// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {StoxReceiptVault} from "../../src/concrete/StoxReceiptVault.sol";
import {LibFacetForward} from "../../src/lib/LibFacetForward.sol";

/// A vault implementation whose fallback delegatecalls a corporate-actions facet at another address, the shape of a
/// facet upgrade. The inherited `name` and `symbol` reach it through that fallback.
contract MovedFacetStoxReceiptVault is StoxReceiptVault {
    address internal immutable I_FACET;

    // forge-lint: disable-next-line(missing-zero-check)
    constructor(address facet) {
        I_FACET = facet;
    }

    fallback() external payable override {
        LibFacetForward.forward(I_FACET);
    }
}
