// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

/// @notice The signature is not a strict DER `SEQUENCE { INTEGER r, INTEGER s }`.
error MalformedDerSignature();

/// @notice `r` or `s` is zero or not below the secp256k1 group order.
error SignatureOutOfRange();

/// @notice The public key is not a DER SubjectPublicKeyInfo of an uncompressed secp256k1 point.
error MalformedPublicKey();

/// @notice The public key's point is not on secp256k1.
error PublicKeyNotOnCurve();

/// @notice The public key is not the expected proposer's.
/// @param expected The expected proposer.
/// @param actual The address of the public key.
error UnexpectedProposer(address expected, address actual);

/// @notice Neither recovery id recovers the proposer from the signature.
/// @param proposer The expected signer.
error ProposerNotRecovered(address proposer);

/// @title LibProposerSignature
/// @notice Turns what a Cloud KMS `EC_SIGN_SECP256K1_SHA256` key returns into what the Safe Transaction Service takes
/// from a delegate: the key's address from its public key, and a 65-byte `r || s || v` from an ASN.1 DER ECDSA
/// signature, which carries no recovery id. `s` is moved to the lower half of the group order and `v` is the one of
/// 27 and 28 that recovers the proposer from the hash.
library LibProposerSignature {
    /// @dev The secp256k1 group order.
    uint256 internal constant N = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;

    /// @dev The secp256k1 field prime.
    uint256 internal constant P = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F;

    /// @dev A DER SubjectPublicKeyInfo of an id-ecPublicKey on secp256k1, up to and including the uncompressed point's
    /// 0x04: SEQUENCE (86) { SEQUENCE (16) { OID 1.2.840.10045.2.1, OID 1.3.132.0.10 }, BIT STRING (66, 0 unused) }.
    bytes internal constant SPKI_PREFIX = hex"3056301006072a8648ce3d020106052b8104000a03420004";

    /// @notice The address of `publicKey`, the DER SubjectPublicKeyInfo in the PEM KMS returns for the key version:
    /// the last 20 bytes of the keccak256 of the point's 64 bytes.
    /// @param publicKey The SubjectPublicKeyInfo.
    /// @return The address.
    function addressOf(bytes memory publicKey) internal pure returns (address) {
        uint256 prefixLength = SPKI_PREFIX.length;
        if (publicKey.length != prefixLength + 64) revert MalformedPublicKey();
        bytes32 prefix;
        bytes32 expectedPrefix;
        bytes memory spkiPrefix = SPKI_PREFIX;
        uint256 x;
        uint256 y;
        bytes32 point;
        assembly ("memory-safe") {
            prefix := keccak256(add(publicKey, 0x20), prefixLength)
            expectedPrefix := keccak256(add(spkiPrefix, 0x20), prefixLength)
            x := mload(add(add(publicKey, 0x20), prefixLength))
            y := mload(add(add(publicKey, 0x40), prefixLength))
            point := keccak256(add(add(publicKey, 0x20), prefixLength), 64)
        }
        if (prefix != expectedPrefix) revert MalformedPublicKey();
        if (x >= P || y >= P || mulmod(y, y, P) != addmod(mulmod(mulmod(x, x, P), x, P), 7, P)) {
            revert PublicKeyNotOnCurve();
        }
        return address(uint160(uint256(point)));
    }

    /// @notice The address of `publicKey`, reverting unless it is `expected`.
    /// @param publicKey The SubjectPublicKeyInfo.
    /// @param expected The proposer configured for the run.
    /// @return The address.
    function checkProposer(bytes memory publicKey, address expected) internal pure returns (address) {
        address actual = addressOf(publicKey);
        if (actual != expected) revert UnexpectedProposer(expected, actual);
        return actual;
    }

    /// @notice `r` and `s` of `der`, a DER `SEQUENCE { INTEGER r, INTEGER s }` with nothing after it, each a minimal
    /// non-negative INTEGER, both in `[1, N)`.
    /// @param der The signature.
    /// @return r The signature's `r`.
    /// @return s The signature's `s`.
    function parseDer(bytes memory der) internal pure returns (uint256 r, uint256 s) {
        // A SEQUENCE with a short-form length: two INTEGERs of at most 33 bytes make at most 70.
        if (der.length < 8 || uint8(der[0]) != 0x30 || uint8(der[1]) != der.length - 2) {
            revert MalformedDerSignature();
        }
        uint256 next;
        (r, next) = readInteger(der, 2);
        (s, next) = readInteger(der, next);
        if (next != der.length) revert MalformedDerSignature();
        if (r == 0 || r >= N || s == 0 || s >= N) revert SignatureOutOfRange();
    }

    /// @notice `s`, or `N - s` when `s` is in the upper half of the group order: the canonical form of EIP-2. Cloud KMS
    /// documents that its secp256k1 keys sign in this lower-S form only; this keeps it so whatever the signer. Both
    /// recover the same signer, each with its own `v`.
    /// @param s The signature's `s`, below `N`.
    /// @return The low `s`.
    function lowS(uint256 s) internal pure returns (uint256) {
        return s > N / 2 ? N - s : s;
    }

    /// @notice The 65-byte `r || s || v` of `der`, a signature of `hash`, with `s` low and `v` the recovery id that
    /// recovers `proposer`.
    /// @param hash The 32 bytes signed: a `safeTxHash` itself, not hashed again.
    /// @param der The DER signature KMS returned.
    /// @param proposer The address the signature must recover.
    /// @return The signature.
    function toSafeSignature(bytes32 hash, bytes memory der, address proposer) internal pure returns (bytes memory) {
        // `ecrecover` returns the zero address for an `r` that is no point's x-coordinate.
        if (proposer == address(0)) revert ProposerNotRecovered(proposer);
        (uint256 r, uint256 s) = parseDer(der);
        s = lowS(s);
        for (uint8 v = 27; v <= 28; v++) {
            if (ecrecover(hash, v, bytes32(r), bytes32(s)) == proposer) {
                return abi.encodePacked(bytes32(r), bytes32(s), v);
            }
        }
        revert ProposerNotRecovered(proposer);
    }

    /// @notice The INTEGER at `offset` of `der` and the offset after it.
    function readInteger(bytes memory der, uint256 offset) private pure returns (uint256 value, uint256 next) {
        if (offset + 2 > der.length || uint8(der[offset]) != 0x02) revert MalformedDerSignature();
        uint256 length = uint8(der[offset + 1]);
        uint256 start = offset + 2;
        next = start + length;
        if (length == 0 || length > 33 || next > der.length) revert MalformedDerSignature();
        uint8 first = uint8(der[start]);
        // Negative, or a leading zero that is not needed to keep the next byte's high bit from reading as a sign.
        if (first >= 0x80 || (first == 0 && length > 1 && uint8(der[start + 1]) < 0x80)) {
            revert MalformedDerSignature();
        }
        // 33 bytes are only a zero ahead of a 32-byte value with its high bit set.
        if (length == 33 && first != 0) revert MalformedDerSignature();
        for (uint256 i = start; i < next; i++) {
            value = (value << 8) | uint8(der[i]);
        }
    }
}
