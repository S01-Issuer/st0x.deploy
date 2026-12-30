// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibLiveVaultUnderlying, LiveVaultUnderlying} from "../../../src/lib/LibLiveVaultUnderlying.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {LibProdDeployV1} from "../../../src/lib/LibProdDeployV1.sol";
import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";

interface IOwner {
    function owner() external view returns (address);
}

/// Every vault a vault deployer created is in `liveVaults` under the underlying its symbol names, Base's
/// apart from those someone other than the Safe or the timelock owns, and `liveVaults` lists nothing else.
contract LibLiveVaultUnderlyingForkTest is Test {
    /// A deployer creates its two beacons, then a receipt and a vault per token, so its vaults are at the even
    /// nonces from 4.
    function isDeployedVault(address deployer, address vault) internal view returns (bool) {
        uint256 nonce = vm.getNonce(deployer);
        for (uint256 n = 4; n < nonce; n += 2) {
            if (vm.computeCreateAddress(deployer, n) == vault) return true;
        }
        return false;
    }

    /// tSPLG tracks SPYM, the same fund renamed.
    function checkSymbol(LiveVaultUnderlying memory vault) internal view {
        string memory symbol = IERC20Metadata(vault.receiptVault).symbol();
        if (keccak256(bytes(symbol)) == keccak256("tSPLG")) {
            assertEq(vault.underlying, "SPYM", symbol);
        } else {
            assertEq(symbol, string.concat("t", vault.underlying), vault.underlying);
        }
    }

    function checkListedVaults(uint256 chainId, address deployer) internal view returns (uint256 listed) {
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.liveVaults();
        for (uint256 i = 0; i < vaults.length; i++) {
            if (vaults[i].chainId != chainId) continue;
            listed++;
            assertTrue(isDeployedVault(deployer, vaults[i].receiptVault), vaults[i].underlying);
            if (bytes(vaults[i].underlying).length > 0) checkSymbol(vaults[i]);
        }
    }

    function checkEveryDeployedVaultIsListed(string memory network, uint256 blockNumber, uint256 chainId) internal {
        vm.createSelectFork(network, blockNumber);
        address deployer = LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1;
        uint256 listed = checkListedVaults(chainId, deployer);
        assertEq(listed, (vm.getNonce(deployer) - 3) / 2, "every deployed vault is listed");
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

    function ownedBySafeOrTimelock(address receiptVault) internal view returns (bool) {
        address owner = IOwner(receiptVault).owner();
        return
            owner == LibSafeInvariants.STOX_TOKEN_OWNER_SAFE || owner == LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK;
    }

    /// The Base vaults in `liveVaults` are exactly the vaults Base's own deployer made that the Safe or the timelock
    /// owns.
    function testEveryBaseVaultTheSafeOrTimelockOwnsIsListed() external {
        vm.createSelectFork(LibRainDeploy.BASE, 77271600);
        address deployer = LibProdDeployV1.OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER;
        uint256 listed = checkListedVaults(LibSafeInvariants.BASE_CHAIN_ID, deployer);
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.liveVaults();
        for (uint256 i = 0; i < vaults.length; i++) {
            if (vaults[i].chainId != LibSafeInvariants.BASE_CHAIN_ID) continue;
            assertTrue(ownedBySafeOrTimelock(vaults[i].receiptVault), vaults[i].underlying);
        }
        uint256 owned = 0;
        uint256 nonce = vm.getNonce(deployer);
        for (uint256 n = 4; n < nonce; n += 2) {
            if (ownedBySafeOrTimelock(vm.computeCreateAddress(deployer, n))) owned++;
        }
        assertEq(listed, owned, "every Base vault the Safe or the timelock owns is listed");
    }
}
