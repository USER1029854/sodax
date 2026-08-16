// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;
pragma abicoder v2;

interface IConnectionV3 {
    /**
        @notice Send the message to a specific network.
        @dev Caller must be an registered BSH.
        @param dstChainId      Network id of destination network
        @param dstAddress   Destination dapp address
        @param payload     Serialized bytes of Service Message
     */
    function sendMessage(
        uint256 dstChainId,
        bytes memory dstAddress,
        bytes memory payload
    ) external payable;

    /**
     *
     * @param srcChainId source Network Chain Id
     * @param srcAddress source dapp address
     * @param connSn connection Sn
     * @param payload serialized bytes of Message
     * @param signatures message signatures
     */
    function verifyMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        uint256 connSn,
        bytes memory payload,
        bytes[] calldata signatures
    ) external;
}
