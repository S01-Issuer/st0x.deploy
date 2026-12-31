// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibSecurity} from "../../../src/lib/LibSecurity.sol";
import {LibUnderlyingSnapshotBuilder, UnderlyingSnapshotRow} from "../../../script/LibUnderlyingSnapshotBuilder.sol";

/// @notice Every row the underlying snapshot is built from has a well-formed
/// ticker, name and ISIN under `LibSecurity`.
contract LibProdTokenConfigSnapshotWellFormedTest is Test {
    function testEverySnapshotRowIsWellFormed() external pure {
        UnderlyingSnapshotRow[] memory rows = LibUnderlyingSnapshotBuilder.productionRows();
        assertGt(rows.length, 0, "rows");
        for (uint256 i = 0; i < rows.length; i++) {
            assertTrue(LibSecurity.tickerWellFormed(bytes(rows[i].ticker)), string.concat(rows[i].ticker, " ticker"));
            assertTrue(LibSecurity.nameWellFormed(bytes(rows[i].name)), string.concat(rows[i].ticker, " name"));
            assertTrue(LibSecurity.isinWellFormed(rows[i].isin), string.concat(rows[i].ticker, " isin"));
        }
    }
}
