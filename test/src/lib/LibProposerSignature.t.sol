// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";

import {
    LibProposerSignature,
    MalformedDerSignature,
    MalformedPublicKey,
    ProposerNotRecovered,
    PublicKeyNotOnCurve,
    SignatureOutOfRange,
    UnexpectedProposer
} from "../../../src/lib/LibProposerSignature.sol";

/// @title LibProposerSignatureTest
/// @notice What a Cloud KMS secp256k1 key returns, made with local keys: a DER SubjectPublicKeyInfo gives the key's
/// address, and a DER signature becomes the 65-byte `r || s || v` that recovers the proposer, with `s` low, whatever
/// the parity, and strictly DER or refused.
contract LibProposerSignatureTest is Test {
    /// The secp256k1 group order and field prime, as SEC 2 gives them.
    uint256 internal constant N = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    uint256 internal constant P = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F;

    function externalAddressOf(bytes memory publicKey) external pure returns (address) {
        return LibProposerSignature.addressOf(publicKey);
    }

    function externalCheckProposer(bytes memory publicKey, address expected) external pure returns (address) {
        return LibProposerSignature.checkProposer(publicKey, expected);
    }

    function externalParseDer(bytes memory der) external pure returns (uint256, uint256) {
        return LibProposerSignature.parseDer(der);
    }

    function externalToSafeSignature(bytes32 hash, bytes memory der, address proposer)
        external
        pure
        returns (bytes memory)
    {
        return LibProposerSignature.toSafeSignature(hash, der, proposer);
    }

    /// The DER SubjectPublicKeyInfo of `wallet`'s public key, as the body of the PEM KMS returns.
    function spki(Vm.Wallet memory wallet) internal pure returns (bytes memory) {
        return
            abi.encodePacked(LibProposerSignature.SPKI_PREFIX, bytes32(wallet.publicKeyX), bytes32(wallet.publicKeyY));
    }

    /// `value` as a minimal DER INTEGER.
    function derInteger(uint256 value) internal pure returns (bytes memory) {
        bytes memory raw = abi.encodePacked(bytes32(value));
        uint256 skip = 0;
        while (skip < 31 && raw[skip] == 0) {
            skip++;
        }
        bool pad = uint8(raw[skip]) >= 0x80;
        bytes memory body = new bytes(32 - skip + (pad ? 1 : 0));
        for (uint256 i = skip; i < 32; i++) {
            body[i - skip + (pad ? 1 : 0)] = raw[i];
        }
        return abi.encodePacked(bytes1(0x02), uint8(body.length), body);
    }

    /// `r` and `s` as a DER ECDSA signature.
    function encodeDer(uint256 r, uint256 s) internal pure returns (bytes memory) {
        bytes memory body = abi.encodePacked(derInteger(r), derInteger(s));
        return abi.encodePacked(bytes1(0x30), uint8(body.length), body);
    }

    function walletOf(uint256 seed) internal returns (Vm.Wallet memory) {
        return vm.createWallet(bound(seed, 1, N - 1));
    }

    /// The address is the last 20 bytes of the keccak256 of the point, as `vm.addr` derives it.
    function testAddressOfIsTheKeysAddress(uint256 seed) external {
        Vm.Wallet memory key = walletOf(seed);
        assertEq(this.externalAddressOf(spki(key)), key.addr, "the key's address");
        assertEq(this.externalCheckProposer(spki(key), key.addr), key.addr, "the expected proposer");
    }

    /// The library's curve constants are secp256k1's.
    function testCurveConstantsAreSecp256k1s() external pure {
        assertEq(LibProposerSignature.N, N, "the group order");
        assertEq(LibProposerSignature.P, P, "the field prime");
    }

    /// A public key as `openssl ec -pubout -outform DER` writes it for a secp256k1 key gives that key's address.
    function testAddressOfReadsAnOpensslPublicKey() external view {
        // As PEM: MFYwEAYHKoZIzj0CAQYFK4EEAAoDQgAEdMdevkG1yBlb2wpXldGIPC7Km7c/H+Jq
        //         hSRNwMDuzUE5QPXYrFqJUiMIsiQbZyTl3Q/Btlf5ktca5tOetgJozw==
        bytes memory publicKey = hex"3056301006072a8648ce3d020106052b8104000a03420004"
            hex"74c75ebe41b5c8195bdb0a5795d1883c2eca9bb73f1fe26a85244dc0c0eecd41"
            hex"3940f5d8ac5a89522308b2241b6724e5dd0fc1b657f992d71ae6d39eb60268cf";
        assertEq(this.externalAddressOf(publicKey), 0xD60717c0F7Db30F610E84fA0ca4959BA6815C26e, "the key's address");
    }

    /// Another key's address is refused, naming both.
    function testCheckProposerRefusesAnotherKey() external {
        Vm.Wallet memory key = vm.createWallet("kms");
        address expected = vm.createWallet("expected").addr;
        vm.expectRevert(abi.encodeWithSelector(UnexpectedProposer.selector, expected, key.addr));
        this.externalCheckProposer(spki(key), expected);
    }

    /// A public key of another length, another algorithm or curve, or a compressed point is refused.
    function testAddressOfRefusesAnotherShape() external {
        bytes memory good = spki(vm.createWallet("shape"));
        vm.expectRevert(MalformedPublicKey.selector);
        this.externalAddressOf(abi.encodePacked(good, bytes1(0)));

        bytes memory short = new bytes(good.length - 1);
        for (uint256 i = 0; i < short.length; i++) {
            short[i] = good[i];
        }
        vm.expectRevert(MalformedPublicKey.selector);
        this.externalAddressOf(short);

        for (uint256 i = 0; i < LibProposerSignature.SPKI_PREFIX.length; i++) {
            bytes memory changed = bytes.concat(good);
            changed[i] = bytes1(uint8(changed[i]) ^ 0x01);
            vm.expectRevert(MalformedPublicKey.selector);
            this.externalAddressOf(changed);
        }
    }

    /// A point that is not on secp256k1, or whose coordinate is not a field element, is refused: `(1, y)` is on the
    /// curve, and `(1 + P, y)` is the same point only modulo `P`; so are `(x, 1)` and `(x, 1 + P)`.
    function testAddressOfRefusesAPointOffTheCurve() external {
        Vm.Wallet memory key = vm.createWallet("curve");
        vm.expectRevert(PublicKeyNotOnCurve.selector);
        this.externalAddressOf(
            abi.encodePacked(LibProposerSignature.SPKI_PREFIX, bytes32(key.publicKeyX), bytes32(key.publicKeyY + 1))
        );
        uint256 y = 0x4218f20ae6c646b363db68605822fb14264ca8d2587fdd6fbc750d587e76a7ee;
        this.externalAddressOf(abi.encodePacked(LibProposerSignature.SPKI_PREFIX, bytes32(uint256(1)), bytes32(y)));
        vm.expectRevert(PublicKeyNotOnCurve.selector);
        this.externalAddressOf(abi.encodePacked(LibProposerSignature.SPKI_PREFIX, bytes32(1 + P), bytes32(y)));
        // A cube root of 1 - 7 modulo `P`.
        uint256 x = 0x146d3b65add9f54ccca28533c88e2cbc63f7443e1658783ab41f8ef97c2a10b5;
        this.externalAddressOf(abi.encodePacked(LibProposerSignature.SPKI_PREFIX, bytes32(x), bytes32(uint256(1))));
        vm.expectRevert(PublicKeyNotOnCurve.selector);
        this.externalAddressOf(abi.encodePacked(LibProposerSignature.SPKI_PREFIX, bytes32(x), bytes32(1 + P)));
    }

    /// A DER signature parses to its `r` and `s`, padded or not.
    function testParseDerReadsRAndS(uint256 seed, bytes32 hash) external {
        (, bytes32 r, bytes32 s) = vm.sign(walletOf(seed), hash);
        (uint256 parsedR, uint256 parsedS) = this.externalParseDer(encodeDer(uint256(r), uint256(s)));
        assertEq(parsedR, uint256(r), "r");
        assertEq(parsedS, uint256(s), "s");
        (parsedR, parsedS) = this.externalParseDer(encodeDer(1, N - 1));
        assertEq(parsedR, 1, "a one-byte r");
        assertEq(parsedS, N - 1, "a 33-byte s");
    }

    /// Anything but a DER SEQUENCE of exactly two minimal non-negative INTEGERs, with nothing after it, is refused.
    function testParseDerRefusesMalformedEncodings() external {
        bytes memory good = encodeDer(0x80 << 248, 0x1234);
        assertEq(good.length, 2 + 35 + 4, "a padded r and a two-byte s");
        bytes[] memory bad = new bytes[](14);
        bad[0] = "";
        // Not a SEQUENCE.
        bad[1] = abi.encodePacked(bytes1(0x31), good[1], slice(good, 2));
        // A byte after the SEQUENCE.
        bad[2] = abi.encodePacked(good, bytes1(0));
        // A byte after `s`, inside the SEQUENCE.
        bad[3] = abi.encodePacked(bytes1(0x30), uint8(good.length - 1), slice(good, 2), bytes1(0));
        // A long-form SEQUENCE length.
        bad[4] = abi.encodePacked(bytes1(0x30), bytes1(0x81), uint8(good.length - 2), slice(good, 2));
        // `s` not an INTEGER.
        bad[5] = hex"3006020101030101";
        // An empty INTEGER.
        bad[6] = hex"3006020002020101";
        // A negative r.
        bad[7] = hex"3006020181020101";
        // A zero r needlessly padded.
        bad[8] = hex"300702020001020101";
        // `s` running past the end.
        bad[9] = hex"300702010102030101";
        // A 33-byte r above 256 bits.
        bad[10] =
            abi.encodePacked(bytes1(0x30), uint8(38), bytes2(0x0221), bytes1(0x01), bytes32(uint256(1)), hex"020101");
        // A length past the end.
        bad[11] = abi.encodePacked(bytes1(0x30), uint8(good.length - 2 + 1), slice(good, 2));
        // A negative s.
        bad[12] = hex"3006020101020181";
        // A 34-byte r.
        bad[13] = abi.encodePacked(
            bytes1(0x30), uint8(39), bytes2(0x0222), bytes1(0x00), bytes1(0x80), bytes32(uint256(1)), hex"020101"
        );
        for (uint256 i = 0; i < bad.length; i++) {
            vm.expectRevert(MalformedDerSignature.selector);
            this.externalParseDer(bad[i]);
        }
        this.externalParseDer(good);
    }

    /// A first byte of exactly 0x80 is a negative INTEGER, as `r` or as `s`; `00 80` is 128.
    function testParseDerRefusesTheSignBoundary() external {
        vm.expectRevert(MalformedDerSignature.selector);
        this.externalParseDer(hex"3006020180020101");
        vm.expectRevert(MalformedDerSignature.selector);
        this.externalParseDer(hex"3006020101020180");
        (uint256 r, uint256 s) = this.externalParseDer(hex"30080202008002020080");
        assertEq(r, 0x80, "a padded r");
        assertEq(s, 0x80, "a padded s");
    }

    /// `r` and `s` of zero, or of the group order, are refused.
    function testParseDerRefusesOutOfRangeValues() external {
        uint256[2][4] memory pairs = [[uint256(0), uint256(1)], [uint256(1), 0], [N, 1], [uint256(1), N]];
        for (uint256 i = 0; i < pairs.length; i++) {
            vm.expectRevert(SignatureOutOfRange.selector);
            this.externalParseDer(encodeDer(pairs[i][0], pairs[i][1]));
        }
        this.externalParseDer(encodeDer(N - 1, N - 1));
    }

    /// `s` above half the group order becomes `N - s`; half of it and below stay.
    function testLowSMovesOnlyTheUpperHalf(uint256 s) external pure {
        s = bound(s, 1, N - 1);
        uint256 low = LibProposerSignature.lowS(s);
        assertLe(low, N / 2, "low");
        assertTrue(low == s || low == N - s, "s or its negation");
        assertEq(LibProposerSignature.lowS(N / 2), N / 2, "half stays");
        assertEq(LibProposerSignature.lowS(N / 2 + 1), N / 2, "just above half moves");
    }

    /// A signature as KMS returns it, low or high `s`, becomes `r || s || v` with `s` low and `v` the recovery id that
    /// recovers the proposer from the hash.
    function testToSafeSignatureRecoversTheProposer(uint256 seed, bytes32 hash, bool high) external {
        Vm.Wallet memory key = walletOf(seed);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, hash);
        bytes memory signature =
            this.externalToSafeSignature(hash, encodeDer(uint256(r), high ? N - uint256(s) : uint256(s)), key.addr);
        assertEq(signature, abi.encodePacked(r, s, v), "vm.sign's low-s signature");
    }

    /// Both recovery ids occur, from a low and from a high `s`.
    function testToSafeSignatureFindsEitherRecoveryId() external {
        Vm.Wallet memory key = vm.createWallet("parity");
        bool[2] memory seen;
        for (uint256 i = 0; i < 64 && !(seen[0] && seen[1]); i++) {
            bytes32 hash = keccak256(abi.encode(i));
            (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, hash);
            bytes memory low = this.externalToSafeSignature(hash, encodeDer(uint256(r), uint256(s)), key.addr);
            bytes memory high = this.externalToSafeSignature(hash, encodeDer(uint256(r), N - uint256(s)), key.addr);
            assertEq(low, abi.encodePacked(r, s, v), "from a low s");
            assertEq(high, low, "from a high s");
            seen[v - 27] = true;
        }
        assertTrue(seen[0] && seen[1], "both recovery ids");
    }

    /// A signature of another hash, or by another key, recovers neither id and is refused.
    function testToSafeSignatureRefusesAnotherSigner() external {
        Vm.Wallet memory key = vm.createWallet("signer");
        bytes32 hash = keccak256("safeTxHash");
        (, bytes32 r, bytes32 s) = vm.sign(key, hash);
        bytes memory signature = encodeDer(uint256(r), uint256(s));
        address other = vm.createWallet("other").addr;
        vm.expectRevert(abi.encodeWithSelector(ProposerNotRecovered.selector, other));
        this.externalToSafeSignature(hash, signature, other);
        vm.expectRevert(abi.encodeWithSelector(ProposerNotRecovered.selector, key.addr));
        this.externalToSafeSignature(keccak256("another"), signature, key.addr);
    }

    /// The zero address is never the proposer: `ecrecover` returns it for an `r` that is no point's x-coordinate, as 5
    /// is not (5^3 + 7 is not a square modulo `P`), so a signature with that `r` would otherwise "recover" it.
    function testToSafeSignatureRefusesTheZeroProposer() external {
        bytes32 hash = keccak256("safeTxHash");
        assertEq(ecrecover(hash, 27, bytes32(uint256(5)), bytes32(uint256(1))), address(0), "recovers zero");
        vm.expectRevert(abi.encodeWithSelector(ProposerNotRecovered.selector, address(0)));
        this.externalToSafeSignature(hash, encodeDer(5, 1), address(0));
    }

    function slice(bytes memory data, uint256 from) internal pure returns (bytes memory out) {
        out = new bytes(data.length - from);
        for (uint256 i = from; i < data.length; i++) {
            out[i - from] = data[i];
        }
    }
}
