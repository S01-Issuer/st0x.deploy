// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";

/// @notice Shard suite keys number the shards in base 26, a to z.
contract StoxDeploySuitesUnderlyingSnapshotShardSuiteTest is Test, BuildSuitesHarness {

    function setUp() external {
    }

    function testShardSuiteKeysCountInBase26() external view {
        assertEq(underlyingSnapshotShardSuiteKey(0), string.concat(UNDERLYING_SNAPSHOT_SHARD_PREFIX, "a"));
        assertEq(underlyingSnapshotShardSuiteKey(25), string.concat(UNDERLYING_SNAPSHOT_SHARD_PREFIX, "z"));
        assertEq(underlyingSnapshotShardSuiteKey(26), string.concat(UNDERLYING_SNAPSHOT_SHARD_PREFIX, "ba"));
        assertEq(underlyingSnapshotShardSuiteKey(675), string.concat(UNDERLYING_SNAPSHOT_SHARD_PREFIX, "zz"));
        assertEq(underlyingSnapshotShardSuiteKey(676), string.concat(UNDERLYING_SNAPSHOT_SHARD_PREFIX, "baa"));
    }

    function testShardSuiteKeysAreDistinct(uint256 a, uint256 b) external view {
        a = bound(a, 0, type(uint16).max);
        b = bound(b, 0, type(uint16).max);
        vm.assume(a != b);
        assertNotEq(underlyingSnapshotShardSuiteKey(a), underlyingSnapshotShardSuiteKey(b));
    }
}
