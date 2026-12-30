// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibLiveVaultUnderlying, LiveVaultUnderlying} from "../../../src/lib/LibLiveVaultUnderlying.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";

/// Every vault the shared vault deployer created is in `liveVaults`, under the underlying its symbol names.
contract LibLiveVaultUnderlyingForkTest is Test {
    function checkEveryDeployedVaultIsListed(string memory network, uint256 blockNumber, uint256 chainId) internal {
        vm.createSelectFork(network, blockNumber);
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.liveVaults();
        uint256 listed = 0;
        for (uint256 i = 0; i < vaults.length; i++) {
            if (vaults[i].chainId != chainId) continue;
            listed++;
            if (bytes(vaults[i].underlying).length > 0) {
                assertEq(
                    IERC20Metadata(vaults[i].receiptVault).symbol(),
                    string.concat("t", vaults[i].underlying),
                    vaults[i].underlying
                );
            }
        }
        // Two beacons, then a receipt and a vault per token.
        uint256 deployerNonce = vm.getNonce(LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        assertEq(listed, (deployerNonce - 3) / 2, "every deployed vault is listed");
    }

    function testEveryEthereumVaultIsListed() external {
        checkEveryDeployedVaultIsListed(LibRainDeploy.ETHEREUM, 26743219, LibSafeInvariants.ETHEREUM_CHAIN_ID);
    }

    function testEveryBscVaultIsListed() external {
        checkEveryDeployedVaultIsListed(LibRainDeploy.BSC, 142370473, LibSafeInvariants.BSC_CHAIN_ID);
    }

    function testEveryHyperEvmVaultIsListed() external {
        checkEveryDeployedVaultIsListed(LibRainDeploy.HYPEREVM, 55283939, LibSafeInvariants.HYPEREVM_CHAIN_ID);
    }

    function testEveryRobinhoodVaultIsListed() external {
        checkEveryDeployedVaultIsListed(LibRainDeploy.ROBINHOOD, 149782767, LibSafeInvariants.ROBINHOOD_CHAIN_ID);
    }

    function testEveryZerogVaultIsListed() external {
        checkEveryDeployedVaultIsListed(LibRainDeploy.ZEROG, 54254482, LibSafeInvariants.ZEROG_CHAIN_ID);
    }
}
