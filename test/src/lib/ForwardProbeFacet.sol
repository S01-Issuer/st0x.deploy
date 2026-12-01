// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

/// @notice Facet double for `LibFacetForward`: records its call context in the
/// storage it runs against, returns or reverts raw bytes, and echoes unmatched
/// calldata.
contract ForwardProbeFacet {
    address public lastSender;
    uint256 public lastValue;
    uint256 public lastWord;

    function record(uint256 word) external payable returns (address) {
        lastSender = msg.sender;
        lastValue = msg.value;
        lastWord = word;
        return address(this);
    }

    function returnRaw(bytes calldata data) external pure {
        assembly ("memory-safe") {
            let ptr := mload(0x40)
            calldatacopy(ptr, data.offset, data.length)
            return(ptr, data.length)
        }
    }

    function returnRepeated(bytes32 word, uint256 count) external pure {
        assembly ("memory-safe") {
            let ptr := mload(0x40)
            for { let i := 0 } lt(i, count) { i := add(i, 1) } { mstore(add(ptr, mul(i, 0x20)), word) }
            return(ptr, mul(count, 0x20))
        }
    }

    function revertRaw(bytes calldata data) external pure {
        assembly ("memory-safe") {
            let ptr := mload(0x40)
            calldatacopy(ptr, data.offset, data.length)
            revert(ptr, data.length)
        }
    }

    fallback(bytes calldata input) external returns (bytes memory) {
        return input;
    }
}
