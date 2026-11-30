// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibTimelockRoleRevoke} from "../../../src/lib/LibTimelockRoleRevoke.sol";

/// @notice External-call harness so `vm.expectRevert` sees the library's
/// reverts at a lower call depth.
contract LibTimelockRoleRevokeHarness {
    function callAssertNotScheduled(
        address timelock,
        uint256 chainId,
        address account,
        bytes32[] memory roles,
        bytes32 salt
    ) external view {
        LibTimelockRoleRevoke.assertNotScheduled(timelock, chainId, account, roles, salt);
    }

    function callAssertRevoked(address authoriser, address account, bytes32[] memory roles) external view {
        LibTimelockRoleRevoke.assertRevoked(authoriser, account, roles);
    }
}
