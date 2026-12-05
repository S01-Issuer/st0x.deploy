// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {OffchainAssetReceiptVault} from "rain-vats-0.2.30/src/abstract/OffchainAssetReceiptVault.sol";
import {StoxReceiptVault} from "../../src/concrete/StoxReceiptVault.sol";

/// Initializes through rain-vats alone, skipping `initializeStoxToken`, so the
/// token config storage is empty as in vaults initialized before
/// `StoxTokenConfigV1`.
contract LegacyInitStoxReceiptVault is StoxReceiptVault {
    function initializeLegacy(bytes memory data) external returns (bytes32) {
        return OffchainAssetReceiptVault.initialize(data);
    }
}
