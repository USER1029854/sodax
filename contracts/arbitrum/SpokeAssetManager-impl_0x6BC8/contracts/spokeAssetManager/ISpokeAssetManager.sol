// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;

interface ISpokeAssetManager {
    function transfer(
        address token,
        bytes calldata to,
        uint256 amount,
        bytes calldata data
    ) external payable;

    function recvMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        uint256 _connSn,
        bytes memory _payload,
        bytes[] calldata signatures
    ) external;
} 