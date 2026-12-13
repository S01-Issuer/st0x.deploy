// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IStoxScriptTool} from "../../../../src/interface/IStoxScript.sol";

/// @dev A script that records no migration of its own, which discovery skips.
contract AToolScriptFixture is IStoxScriptTool {
    function stoxScriptTool() external pure returns (bool) {
        return true;
    }
}
