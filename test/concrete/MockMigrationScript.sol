// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";

import {IStoxScript, ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {GasBurner} from "./GasBurner.sol";

/// @notice The mock script refuses to author.
error MockRefused();

/// @notice The mock script's post-state does not hold after its bundle executed.
error MockPostStateFailed();

/// @notice The mock script's pre-flight sees state an earlier mock script left behind outside its Safe transaction.
error MockLeakSeen();

/// @dev The Safe storage slot a leaking mock script writes outside its Safe transaction.
bytes32 constant MOCK_LEAK_SLOT = keccak256("mock-migration-script.leak");

/// @notice How a mock script's `bundle()` and `run()` behave.
enum MockMode {
    /// Authors its bundle and returns its hash.
    Author,
    /// Refuses in its pre-flight with a custom error.
    Refuse,
    /// Panics in its pre-flight.
    Panic,
    /// Reverts in its pre-flight with no revert data.
    EmptyRevert,
    /// Reverts in its pre-flight with a reason string.
    StringRevert,
    /// Executes its bundle in `run()`, then reverts with a custom error.
    FailPostState,
    /// Authors its bundle, then writes `MOCK_LEAK_SLOT` on the Safe outside its Safe transaction.
    Leak,
    /// Executes its bundle without its record, the burn alone, and returns its hash.
    OmitRecord,
    /// `bundle()` returns no transactions.
    EmptyBundle,
    /// Tries a Safe transaction with no signatures, which reverts, then authors its bundle and returns its hash.
    TryUnsigned,
    /// Calls `execTransaction` with a static call, which reverts, then refuses in its pre-flight with a custom error.
    StaticExecThenRefuse
}

/// @notice A migration script whose bundle is a Safe `changeThreshold`, if one is set, then `burn(slots)` on a
/// `GasBurner`, if `slots` is non-zero or padding is set, then its record; its `bundle()` and `run()` behave as its
/// `MockMode` says.
contract MockMigrationScript is Script, IStoxScript {
    bytes32 internal immutable I_ID;
    bytes32 internal immutable I_ONTO;
    bool internal immutable I_HISTORY;
    GasBurner internal sBurner;
    uint256 internal immutable I_SLOTS;
    MockMode internal sMode;
    bool internal sRewrite;
    uint256 internal sThreshold;
    uint256 internal sPadding;

    constructor(bytes32 id, bytes32 onto, bool history, uint256 slots, MockMode mode) {
        I_ID = id;
        I_ONTO = onto;
        I_HISTORY = history;
        sBurner = new GasBurner();
        I_SLOTS = slots;
        sMode = mode;
    }

    /// @param mode How `bundle()` and `run()` behave from now on.
    function setMode(MockMode mode) external {
        sMode = mode;
    }

    /// @param rewrite Whether the bundle rewrites the burner's first slots instead of burning fresh ones.
    function setRewrite(bool rewrite) external {
        sRewrite = rewrite;
    }

    /// @param threshold The threshold the bundle sets first, or zero for none.
    function setThreshold(uint256 threshold) external {
        sThreshold = threshold;
    }

    /// @param padding How many zero bytes the burner call's data carries after its arguments.
    function setPadding(uint256 padding) external {
        sPadding = padding;
    }

    /// @param newBurner The burner the bundle calls from now on.
    function setBurner(GasBurner newBurner) external {
        sBurner = newBurner;
    }

    /// @return The burner the bundle calls.
    function burner() external view returns (GasBurner) {
        return sBurner;
    }

    function declared() internal view returns (ScriptDeclaration memory) {
        return ScriptDeclaration({id: I_ID, onto: I_ONTO, history: I_HISTORY});
    }

    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        revert("not read");
    }

    /// @return The bundle, after the pre-flight.
    function bundle() public view returns (SafeTx[] memory) {
        preflight();
        return authorBundle();
    }

    function authorBundle() internal view returns (SafeTx[] memory txs) {
        if (sMode == MockMode.EmptyBundle) return txs;
        bool record = sMode != MockMode.OmitRecord;
        bool burns = I_SLOTS > 0 || sPadding > 0;
        txs = new SafeTx[]((sThreshold > 0 ? 1 : 0) + (burns ? 1 : 0) + (record ? 1 : 0));
        uint256 at = 0;
        if (sThreshold > 0) {
            address safe = LibSafeInvariants.safeForChainId(block.chainid);
            txs[at++] = SafeTx({
                to: safe,
                value: 0,
                data: abi.encodeWithSignature("changeThreshold(uint256)", sThreshold),
                operation: Enum.Operation.Call
            });
        }
        if (burns) {
            txs[at++] = SafeTx({
                to: address(sBurner),
                value: 0,
                data: abi.encodePacked(
                    sRewrite ? abi.encodeCall(GasBurner.rewrite, (I_SLOTS)) : abi.encodeCall(GasBurner.burn, (I_SLOTS)),
                    new bytes(sPadding)
                ),
                operation: Enum.Operation.Call
            });
        }
        if (record) txs[at] = LibStoxMigrations.recordTx(declared());
    }

    /// @return The bundle's hash at the Safe's nonce.
    function run() external returns (bytes32) {
        Safe safe = Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
        LibStoxMigrations.assertNext(declared(), address(safe));
        SafeTx[] memory txs = bundle();
        bytes32 hash = LibSafeTx.bundleSafeTxHash(safe, txs, safe.nonce());
        if (sMode == MockMode.TryUnsigned) {
            try safe.execTransaction(
                address(safe), 0, "", Enum.Operation.Call, 0, 0, 0, address(0), payable(address(0)), ""
            ) {}
                catch {}
        }
        LibSafeFork.executeBundle(vm, safe, txs);
        if (sMode == MockMode.FailPostState) revert MockPostStateFailed();
        if (sMode != MockMode.OmitRecord) LibStoxMigrations.assertRecorded(declared());
        if (sMode == MockMode.Leak) vm.store(address(safe), MOCK_LEAK_SLOT, bytes32(uint256(1)));
        return hash;
    }

    /// @dev Refuses, panics or reverts as the mode says, and refuses state a leaking mock left behind.
    function preflight() internal view {
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        if (vm.load(safe, MOCK_LEAK_SLOT) != 0) revert MockLeakSeen();
        MockMode mode = sMode;
        if (mode == MockMode.Refuse) revert MockRefused();
        if (mode == MockMode.Panic) assert(false);
        if (mode == MockMode.EmptyRevert) revert();
        if (mode == MockMode.StringRevert) revert("mock refused");
        if (mode == MockMode.StaticExecThenRefuse) {
            (bool executed,) = safe.staticcall(
                abi.encodeCall(
                    Safe.execTransaction,
                    (safe, 0, "", Enum.Operation.Call, 0, 0, 0, address(0), payable(address(0)), "")
                )
            );
            if (!executed) revert MockRefused();
        }
    }
}
