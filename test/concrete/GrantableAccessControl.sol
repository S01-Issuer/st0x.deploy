// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {AccessControl} from "@openzeppelin-contracts-5.7.0/access/AccessControl.sol";

/// @notice An `AccessControl` on which anyone grants any role, so a test sets
/// role membership at an etched address without running a constructor there.
contract GrantableAccessControl is AccessControl {
    function grant(bytes32 role, address account) external {
        _grantRole(role, account);
    }
}
