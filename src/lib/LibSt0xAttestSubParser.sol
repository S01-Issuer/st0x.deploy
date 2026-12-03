// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {AuthoringMetaV2} from "rainlang-0.2.41/src/interface/ISubParserV4.sol";
import {OperandV2} from "rainlang-0.2.41/src/interface/IInterpreterV4.sol";
import {LibSubParse} from "rainlang-0.2.41/src/lib/parse/LibSubParse.sol";

import {
    CONTEXT_ATTESTATION_ROW_CURRENCY,
    CONTEXT_ATTESTATION_ROW_PRICE,
    CONTEXT_ATTESTATION_ROW_SOURCE,
    CONTEXT_ATTESTATION_ROW_TICKER,
    CONTEXT_ATTESTATION_ROW_TIME,
    CONTEXT_ATTESTOR_0_COLUMN,
    CONTEXT_DOMAIN_SEPARATORS_COLUMN,
    CONTEXT_LEAD_COLUMN,
    CONTEXT_MINT_COLUMN,
    CONTEXT_MINT_ROW_AMOUNT,
    CONTEXT_MINT_ROW_TOKEN,
    CONTEXT_SIGNERS_COLUMN,
    CONTEXT_SIGNERS_ROW_ATTESTOR_0,
    CONTEXT_SIGNERS_ROW_LEAD
} from "./LibSt0xAttestContext.sol";

/// @dev The build depth of the parse meta. One layer of bloom filter is
/// enough for sixteen words; the build reverts if it is not.
uint8 constant PARSE_META_BUILD_DEPTH = 1;

/// @dev Index of `lead` in the word list.
uint256 constant SUB_PARSER_WORD_LEAD = 0;
/// @dev Index of `attestor` in the word list.
uint256 constant SUB_PARSER_WORD_ATTESTOR = 1;
/// @dev Index of `lead-ticker` in the word list.
uint256 constant SUB_PARSER_WORD_LEAD_TICKER = 2;
/// @dev Index of `lead-price` in the word list.
uint256 constant SUB_PARSER_WORD_LEAD_PRICE = 3;
/// @dev Index of `lead-time` in the word list.
uint256 constant SUB_PARSER_WORD_LEAD_TIME = 4;
/// @dev Index of `attested-ticker` in the word list.
uint256 constant SUB_PARSER_WORD_ATTESTED_TICKER = 5;
/// @dev Index of `attested-price` in the word list.
uint256 constant SUB_PARSER_WORD_ATTESTED_PRICE = 6;
/// @dev Index of `attested-time` in the word list.
uint256 constant SUB_PARSER_WORD_ATTESTED_TIME = 7;
/// @dev Index of `mint-token` in the word list.
uint256 constant SUB_PARSER_WORD_MINT_TOKEN = 8;
/// @dev Index of `mint-amount` in the word list.
uint256 constant SUB_PARSER_WORD_MINT_AMOUNT = 9;
/// @dev Index of `lead-domain` in the word list.
uint256 constant SUB_PARSER_WORD_LEAD_DOMAIN = 10;
/// @dev Index of `attestor-domain` in the word list.
uint256 constant SUB_PARSER_WORD_ATTESTOR_DOMAIN = 11;
/// @dev Index of `lead-source` in the word list.
uint256 constant SUB_PARSER_WORD_LEAD_SOURCE = 12;
/// @dev Index of `lead-currency` in the word list.
uint256 constant SUB_PARSER_WORD_LEAD_CURRENCY = 13;
/// @dev Index of `attested-source` in the word list.
uint256 constant SUB_PARSER_WORD_ATTESTED_SOURCE = 14;
/// @dev Index of `attested-currency` in the word list.
uint256 constant SUB_PARSER_WORD_ATTESTED_CURRENCY = 15;
/// @dev Index of `underlying-ticker` in the word list.
uint256 constant SUB_PARSER_WORD_UNDERLYING_TICKER = 16;

/// @dev The number of words. The parse meta, the word parsers and the operand
/// handlers are all indexed by the constants above, so all three are this
/// long.
uint256 constant SUB_PARSER_WORD_PARSERS_LENGTH = 17;

/// @dev The number of extern opcodes.
uint256 constant EXTERN_OPCODES_LENGTH = 1;

/// @title LibSt0xAttestSubParser
/// @notice The words of `St0xAttestSubParser`. Each one names a cell of the
/// grid in `LibSt0xAttestContext` and subparses to a `context` opcode.
///
/// `lead` and `attestor<N>` read the signers column: the account whose
/// signature `LibContext.buildV2` verified for each attestation. `lead` is its
/// own word; the pool indexes from zero separately from it. `lead-domain` and
/// `attestor-domain<N>` read the domain separators column, in the same rows.
///
/// A word whose cell is not in the grid at eval, such as `attestor<3>` when
/// two pool attestations were provided, reverts there: the `context` opcode
/// bounds-checks its read.
library LibSt0xAttestSubParser {
    /// @notice `lead`: the verified signer of the lead attestation.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserLead(uint256, uint256, OperandV2) internal pure returns (bool, bytes memory, bytes32[] memory) {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(CONTEXT_SIGNERS_COLUMN, CONTEXT_SIGNERS_ROW_LEAD);
    }

    /// @notice `attestor<N>`: the verified signer of pool attestation `N`.
    /// @param operand `N`, a uint16 from the operand handler. `subParserContext`
    /// reverts `ContextGridOverflow` when the row exceeds a byte.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserAttestor(uint256, uint256, OperandV2 operand)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(
            CONTEXT_SIGNERS_COLUMN, CONTEXT_SIGNERS_ROW_ATTESTOR_0 + uint256(OperandV2.unwrap(operand))
        );
    }

    /// @notice `lead-ticker`: the ticker the lead attested.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserLeadTicker(uint256, uint256, OperandV2)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(CONTEXT_LEAD_COLUMN, CONTEXT_ATTESTATION_ROW_TICKER);
    }

    /// @notice `lead-price`: the price the lead attested.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserLeadPrice(uint256, uint256, OperandV2)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(CONTEXT_LEAD_COLUMN, CONTEXT_ATTESTATION_ROW_PRICE);
    }

    /// @notice `lead-time`: the time the lead attested.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserLeadTime(uint256, uint256, OperandV2)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(CONTEXT_LEAD_COLUMN, CONTEXT_ATTESTATION_ROW_TIME);
    }

    /// @notice `attested-ticker<N>`: the ticker pool attestor `N` attested.
    /// @param operand `N`.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserAttestedTicker(uint256, uint256, OperandV2 operand)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(
            CONTEXT_ATTESTOR_0_COLUMN + uint256(OperandV2.unwrap(operand)), CONTEXT_ATTESTATION_ROW_TICKER
        );
    }

    /// @notice `attested-price<N>`: the price pool attestor `N` attested.
    /// @param operand `N`.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserAttestedPrice(uint256, uint256, OperandV2 operand)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(
            CONTEXT_ATTESTOR_0_COLUMN + uint256(OperandV2.unwrap(operand)), CONTEXT_ATTESTATION_ROW_PRICE
        );
    }

    /// @notice `attested-time<N>`: the time pool attestor `N` attested.
    /// @param operand `N`.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserAttestedTime(uint256, uint256, OperandV2 operand)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(
            CONTEXT_ATTESTOR_0_COLUMN + uint256(OperandV2.unwrap(operand)), CONTEXT_ATTESTATION_ROW_TIME
        );
    }

    /// @notice `mint-token`: the address of the token being minted.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserMintToken(uint256, uint256, OperandV2)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(CONTEXT_MINT_COLUMN, CONTEXT_MINT_ROW_TOKEN);
    }

    /// @notice `mint-amount`: the amount the mint is requesting.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserMintAmount(uint256, uint256, OperandV2)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(CONTEXT_MINT_COLUMN, CONTEXT_MINT_ROW_AMOUNT);
    }

    /// @notice `lead-domain`: the EIP-712 domain separator the lead's signature
    /// verified under.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserLeadDomain(uint256, uint256, OperandV2)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(CONTEXT_DOMAIN_SEPARATORS_COLUMN, CONTEXT_SIGNERS_ROW_LEAD);
    }

    /// @notice `attestor-domain<N>`: the EIP-712 domain separator pool attestor
    /// `N`'s signature verified under.
    /// @param operand `N`, a uint16 from the operand handler. `subParserContext`
    /// reverts `ContextGridOverflow` when the row exceeds a byte.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserAttestorDomain(uint256, uint256, OperandV2 operand)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(
            CONTEXT_DOMAIN_SEPARATORS_COLUMN, CONTEXT_SIGNERS_ROW_ATTESTOR_0 + uint256(OperandV2.unwrap(operand))
        );
    }

    /// @notice `lead-source`: the source the lead attested.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserLeadSource(uint256, uint256, OperandV2)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(CONTEXT_LEAD_COLUMN, CONTEXT_ATTESTATION_ROW_SOURCE);
    }

    /// @notice `lead-currency`: the currency the lead attested.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserLeadCurrency(uint256, uint256, OperandV2)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(CONTEXT_LEAD_COLUMN, CONTEXT_ATTESTATION_ROW_CURRENCY);
    }

    /// @notice `attested-source<N>`: the source pool attestor `N` attested.
    /// @param operand `N`.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserAttestedSource(uint256, uint256, OperandV2 operand)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(
            CONTEXT_ATTESTOR_0_COLUMN + uint256(OperandV2.unwrap(operand)), CONTEXT_ATTESTATION_ROW_SOURCE
        );
    }

    /// @notice `attested-currency<N>`: the currency pool attestor `N` attested.
    /// @param operand `N`.
    /// @return Whether the sub parse succeeded.
    /// @return The bytecode for the context opcode.
    /// @return The constants for the context opcode, always empty.
    //slither-disable-next-line dead-code
    function subParserAttestedCurrency(uint256, uint256, OperandV2 operand)
        internal
        pure
        returns (bool, bytes memory, bytes32[] memory)
    {
        //slither-disable-next-line unused-return
        return LibSubParse.subParserContext(
            CONTEXT_ATTESTOR_0_COLUMN + uint256(OperandV2.unwrap(operand)), CONTEXT_ATTESTATION_ROW_CURRENCY
        );
    }

    /// @notice The authoring meta for every word, in word index order.
    /// `script/BuildAuthoringMeta.sol` writes it to `meta/` and
    /// `script/Build.sol` builds the parse meta from it.
    /// @return The ABI encoded `AuthoringMetaV2[]`.
    //slither-disable-next-line dead-code
    function authoringMetaV2() internal pure returns (bytes memory) {
        AuthoringMetaV2[] memory meta = new AuthoringMetaV2[](SUB_PARSER_WORD_PARSERS_LENGTH);
        meta[SUB_PARSER_WORD_LEAD] = AuthoringMetaV2(
            "lead",
            "The verified signer of the lead attestation. The lead's attestation is mandatory, so it is its own word and never attestor<0>. No operand. An identity: compare it with binary-equal-to, binary-in or binary-unique, never numerically."
        );
        meta[SUB_PARSER_WORD_ATTESTOR] = AuthoringMetaV2(
            "attestor",
            "The verified signer of pool attestation N, where N is the operand and is required. The pool indexes from zero separately from the lead, so attestor<0> is the first pool attestor. An identity: compare it with binary-equal-to, binary-in or binary-unique, never numerically. Reverts at eval if fewer than N+1 pool attestations were provided."
        );
        meta[SUB_PARSER_WORD_LEAD_TICKER] = AuthoringMetaV2(
            "lead-ticker",
            "The ticker the lead attested, as an IntOrAString bytes32, so a Rainlang string literal compares equal to it. No operand. A string: compare it with binary-equal-to, never numerically."
        );
        meta[SUB_PARSER_WORD_LEAD_PRICE] =
            AuthoringMetaV2("lead-price", "The price the lead attested, as a Rain Float. No operand.");
        meta[SUB_PARSER_WORD_LEAD_TIME] = AuthoringMetaV2(
            "lead-time", "The time the lead attested, as a Rain Float in seconds comparable against now(). No operand."
        );
        meta[SUB_PARSER_WORD_ATTESTED_TICKER] = AuthoringMetaV2(
            "attested-ticker",
            "The ticker pool attestor N attested, as an IntOrAString bytes32, so a Rainlang string literal compares equal to it. N is the operand and is required. A string: compare it with binary-equal-to, never numerically. Reverts at eval if fewer than N+1 pool attestations were provided."
        );
        meta[SUB_PARSER_WORD_ATTESTED_PRICE] = AuthoringMetaV2(
            "attested-price",
            "The price pool attestor N attested, as a Rain Float. N is the operand and is required. Reverts at eval if fewer than N+1 pool attestations were provided."
        );
        meta[SUB_PARSER_WORD_ATTESTED_TIME] = AuthoringMetaV2(
            "attested-time",
            "The time pool attestor N attested, as a Rain Float in seconds comparable against now(). N is the operand and is required. Reverts at eval if fewer than N+1 pool attestations were provided."
        );
        meta[SUB_PARSER_WORD_MINT_TOKEN] = AuthoringMetaV2(
            "mint-token",
            "The address of the token the mint is requested for. No operand. An identity: compare it with binary-equal-to, never numerically."
        );
        meta[SUB_PARSER_WORD_MINT_AMOUNT] = AuthoringMetaV2(
            "mint-amount", "The amount of the token being requested for the mint, as a Rain Float. No operand."
        );
        meta[SUB_PARSER_WORD_LEAD_DOMAIN] = AuthoringMetaV2(
            "lead-domain",
            "The EIP-712 domain separator the lead's signature verified under. No operand. Compare it with binary-equal-to, never numerically."
        );
        meta[SUB_PARSER_WORD_ATTESTOR_DOMAIN] = AuthoringMetaV2(
            "attestor-domain",
            "The EIP-712 domain separator pool attestor N's signature verified under, where N is the operand and is required. Compare it with binary-equal-to, never numerically. Reverts at eval if fewer than N+1 pool attestations were provided."
        );
        meta[SUB_PARSER_WORD_LEAD_SOURCE] = AuthoringMetaV2(
            "lead-source",
            "The source the lead attested its price from, as an IntOrAString bytes32, so a Rainlang string literal compares equal to it. No operand. A string: compare it with binary-equal-to, never numerically."
        );
        meta[SUB_PARSER_WORD_LEAD_CURRENCY] = AuthoringMetaV2(
            "lead-currency",
            "The currency the lead attested its price in, as an IntOrAString bytes32, so a Rainlang string literal compares equal to it. No operand. A string: compare it with binary-equal-to, never numerically."
        );
        meta[SUB_PARSER_WORD_ATTESTED_SOURCE] = AuthoringMetaV2(
            "attested-source",
            "The source pool attestor N attested its price from, as an IntOrAString bytes32, so a Rainlang string literal compares equal to it. N is the operand and is required. A string: compare it with binary-equal-to, never numerically. Reverts at eval if fewer than N+1 pool attestations were provided."
        );
        meta[SUB_PARSER_WORD_ATTESTED_CURRENCY] = AuthoringMetaV2(
            "attested-currency",
            "The currency pool attestor N attested its price in, as an IntOrAString bytes32, so a Rainlang string literal compares equal to it. N is the operand and is required. A string: compare it with binary-equal-to, never numerically. Reverts at eval if fewer than N+1 pool attestations were provided."
        );
        meta[SUB_PARSER_WORD_UNDERLYING_TICKER] = AuthoringMetaV2(
            "underlying-ticker",
            "The underlyingTicker() of the token address input, read at eval, as an IntOrAString bytes32 so it compares binary-equal to the attested tickers. One input, one output, no operand. Reverts at eval if the input has bits set above the low 160 so is not an address, if the token does not implement underlyingTicker(), or if the ticker is empty or longer than 31 bytes. A string: compare it with binary-equal-to, never numerically."
        );
        return abi.encode(meta);
    }
}
