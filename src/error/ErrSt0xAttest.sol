// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

/// @notice `underlying-ticker` read an empty `underlyingTicker()`.
/// @param token The token read.
error UnderlyingTickerEmpty(address token);

/// @notice `underlying-ticker` read an `underlyingTicker()` longer than the 31
/// bytes an `IntOrAString` holds. Refused rather than truncated, since a
/// truncated ticker can be another token's.
/// @param token The token read.
/// @param length The ticker's length in bytes.
error UnderlyingTickerTooLong(address token, uint256 length);

/// @notice `underlying-ticker` input has bits set above the low 160, so it is
/// not an address. Refused rather than truncated, since the truncation is
/// another address.
/// @param input The input as given.
error UnderlyingTickerNotAnAddress(bytes32 input);
