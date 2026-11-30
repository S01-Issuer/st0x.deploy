// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";

import {
    REVOKE_SERVICE_SIGNER_SALT,
    revokeServiceSignerRoles
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibTimelockRoleRevoke} from "../../src/lib/LibTimelockRoleRevoke.sol";
import {LibLocalProdState} from "../lib/LibLocalProdState.sol";

/// @title ScheduleRevokeServiceSignerOperationIdsTest
/// @notice The service-signer revoke's operation id, batch and `scheduleBatch`
/// calldata on every deployment chain. Oracle: the values `LibServiceSignerRevoke`
/// produced at efafdd82f887703ec41dcda1111cf16f4244ad5f, the batch hashed as
/// `keccak256(abi.encode(targets, values, payloads))`.
contract ScheduleRevokeServiceSignerOperationIdsTest is Test {
    function expected(uint256 chainId) internal pure returns (bytes32 id, bytes32 batchHash, bytes32 calldataHash) {
        if (chainId == LibSafeInvariants.BASE_CHAIN_ID) {
            return (
                0x9bf64b155ee7149703e8b5d024a55fb2fb60ca4056b831f87306d2d4e2283ff7,
                0x7f6d201d06622f9470d8dac2b3a18d76fafd18ae8175db0ddd1a65ae6262a5bb,
                0x2b4c3952e68234af7f1894ab249d66ecda6099759869811dd942e5f0e3f2e899
            );
        }
        if (chainId == LibSafeInvariants.ZEROG_CHAIN_ID) {
            return (
                0x9ac40bea96618fc32c6bb0760b483a226c64d9b85681129b0df3fedba3c51be5,
                0xf60dab4ec41066bb43fba4accf5dd2625043cf9fd369c5764330517df8e6a3e8,
                0x0b1a2ed2b502d86785f36272836e21c29fd8d67ad39daffa280007cec54d1590
            );
        }
        if (
            chainId == LibSafeInvariants.ETHEREUM_CHAIN_ID || chainId == LibSafeInvariants.HYPEREVM_CHAIN_ID
                || chainId == LibSafeInvariants.ROBINHOOD_CHAIN_ID || chainId == LibSafeInvariants.BSC_CHAIN_ID
        ) {
            return (
                0x15e9449534742dc754bae05de541c415461fe53fd917581192e7d38fca4046dc,
                0xab57918184e71b2f5e3fce10bc1aaba278f086abea496082b539f104fe20294c,
                0x1a34cc7a7930ccd39eaeadc97139ecfcfc902621581b379a73e01c9ce1e49cac
            );
        }
        revert("unexpected chain");
    }

    function testOperationIdBatchAndScheduleCalldataOnEveryChain() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 c = 0; c < chainIds.length; c++) {
            uint256 chainId = chainIds[c];
            (bytes32 id, bytes32 batchHash, bytes32 calldataHash) = expected(chainId);
            address timelock = LibLocalProdState.timelock(vm, chainId);
            address account = LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C;
            address authoriser = LibAuthoriserInvariants.authoriserForChainId(chainId);

            (address[] memory targets, uint256[] memory values, bytes[] memory payloads) =
                LibTimelockRoleRevoke.batch(authoriser, account, revokeServiceSignerRoles());
            assertEq(keccak256(abi.encode(targets, values, payloads)), batchHash, "batch");
            assertEq(
                LibTimelockRoleRevoke.operationId(
                    timelock, authoriser, account, revokeServiceSignerRoles(), REVOKE_SERVICE_SIGNER_SALT
                ),
                id,
                "operation id"
            );
            assertEq(
                keccak256(
                    LibTimelockRoleRevoke.scheduleCalldata(
                        authoriser, account, revokeServiceSignerRoles(), REVOKE_SERVICE_SIGNER_SALT
                    )
                ),
                calldataHash,
                "schedule calldata"
            );
        }
    }
}
