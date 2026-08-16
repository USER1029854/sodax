// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;

interface IRateLimits {
    function update(
        address from,
        address to,
        uint256 value,
        uint256 supply,
        uint256 fromBalance,
        uint256 toBalance
    ) external;
}
