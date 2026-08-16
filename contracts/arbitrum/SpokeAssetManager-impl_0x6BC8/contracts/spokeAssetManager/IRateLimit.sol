// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;

interface IRateLimit {
    function verifyWithdraw(address token, uint256 amount) external;
}
