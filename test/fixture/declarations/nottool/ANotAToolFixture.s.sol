// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IStoxScriptTool} from "../../../../src/interface/IStoxScript.sol";

/// @dev A script that declares nothing and whose tool answer is false, which discovery refuses.
contract ANotAToolFixture is IStoxScriptTool {
    function stoxScriptTool() external pure returns (bool) {
        return false;
    }
}
