// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {CorporateActionsFacetNotDeployed} from "../error/ErrCorporateAction.sol";

/// @title LibFacetForward
/// @notice Forwards the current call to a facet by delegatecall.
library LibFacetForward {
    /// @notice Delegatecalls `facet` with this call's full calldata, then
    /// returns the facet's returndata on success or reverts with it on
    /// failure. Never returns to the caller.
    /// @dev Calldata and returndata are copied to the free memory pointer,
    /// which is not advanced because execution ends in this function.
    /// @param facet The facet to delegatecall. Reverts with
    /// `CorporateActionsFacetNotDeployed(facet)` when it has no code, because a
    /// delegatecall into empty code succeeds with no returndata.
    function forward(address facet) internal {
        bytes4 notDeployed = CorporateActionsFacetNotDeployed.selector;
        assembly ("memory-safe") {
            if iszero(extcodesize(facet)) {
                mstore(0, notDeployed)
                mstore(4, facet)
                revert(0, 0x24)
            }
            let ptr := mload(0x40)
            calldatacopy(ptr, 0, calldatasize())
            let success := delegatecall(gas(), facet, ptr, calldatasize(), 0, 0)
            returndatacopy(ptr, 0, returndatasize())
            switch success
            case 0 { revert(ptr, returndatasize()) }
            default { return(ptr, returndatasize()) }
        }
    }
}
