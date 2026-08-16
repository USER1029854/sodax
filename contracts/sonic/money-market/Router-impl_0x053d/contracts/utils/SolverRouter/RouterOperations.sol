// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

/**
 * @title RouterOperations
 * @notice Abstract contract providing basic operations
 */
abstract contract RouterOperations {
    function add(uint256 a, uint256 b) external pure returns (uint256) {
        return a + b;
    }

    function sub(uint256 a, uint256 b) external pure returns (uint256) {
        return a - b;
    }

    function mul(uint256 a, uint256 b) external pure returns (uint256) {
        return a * b;
    }

    function div(uint256 a, uint256 b) external pure returns (uint256) {
        require(b > 0, 'Division by zero');
        return a / b;
    }

    function min(uint256 a, uint256 b) external pure returns (uint256) {
        return a < b ? a : b;
    }

    function max(uint256 a, uint256 b) external pure returns (uint256) {
        return a > b ? a : b;
    }

    function avg(uint256 a, uint256 b) external pure returns (uint256) {
        return (a + b) / 2;
    }

    function abs(int256 a) external pure returns (uint256) {
        return uint256(a < 0 ? -a : a);
    }

    function percentage(uint256 amount, uint256 share) external pure returns (uint256) {
        return (amount * share) / 10000;
    }

    function assertLargerThan(uint256 a, uint256 b) external pure returns (bool) {
        require(a > b, 'Value not larger than threshold');
        return true;
    }

    function assertLargerThanOrEqual(uint256 a, uint256 b) external pure returns (bool) {
        require(a >= b, 'Value not larger than or equal to threshold');
        return true;
    }

    function getBalance(address account) external view returns (uint256) {
        return account.balance;
    }


} 