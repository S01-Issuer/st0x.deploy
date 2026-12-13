// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {
    ScheduleRevokeServiceSignerDepositWithdraw
} from "./20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol`, writing its artifact where the chain says.
contract ChainedScheduleRevokeServiceSignerDepositWithdraw is
    ScheduleRevokeServiceSignerDepositWithdraw,
    ChainedArtifactPath
{
    /// @inheritdoc ScheduleRevokeServiceSignerDepositWithdraw
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
