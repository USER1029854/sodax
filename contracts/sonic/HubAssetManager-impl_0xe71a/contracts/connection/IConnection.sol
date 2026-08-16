// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;

interface IConnection {
    function sendMessage(
        uint256 dstChainId,
        bytes memory dstAddress,
        bytes memory payload
    ) external payable;

    function verifyMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        uint256 connSn,
        bytes memory payload,
        bytes[] calldata signatures
    ) external;

    function chainId() external view returns (uint256);
}
