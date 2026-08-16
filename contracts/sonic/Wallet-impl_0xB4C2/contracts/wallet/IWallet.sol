// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

/// @title IWallet Interface
/// @notice Interface for the Wallet contract.
interface IWallet {
    /// @notice Represents a contract call to be executed.
    struct ContractCall {
        address addr;     // Target address of the call
        uint256 value;    // Ether value to send
        bytes data;       // Calldata for the call
    }

    struct TransferData {
        address token;
        bytes from;
        address to;
        uint256 amount;
        bytes data;
    }

    /// @notice Receives and processes a verified cross-chain message.
    /// @param srcChainId The chain ID of the originating chain.
    /// @param srcAddress The address of the sender on the originating chain.
    /// @param _connSn The unique identifier for the message.
    /// @param _payload The encoded payload containing call data.
    /// @param signatures An array of signatures for verifying the message.
    function recvMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        uint256 _connSn,
        bytes memory _payload,
        bytes[] calldata signatures
    ) external;

    /// @notice Receives a message from the MPC relay (NEAR Chain Signatures).
    /// @param srcChainId The chain ID of the originating chain.
    /// @param messageId Off-chain message identifier hash, used for replay protection.
    /// @param srcAddress The address of the sender on the originating chain.
    /// @param _payload The encoded payload containing call data.
    function recvMessage(
        uint256 srcChainId,
        bytes32 messageId,
        bytes calldata srcAddress,
        bytes memory _payload
    ) external;

    /// @notice Allows the asset manager to execute calls on behalf of the wallet.
    /// @param token The address of the token being transferred.
    /// @param from The address of the sender.
    /// @param to The address of the recipient.
    /// @param amount The amount of tokens being transferred.
    /// @param data data associated with the transfer.    
    function assetManagerHook(address token, bytes memory from, address to, uint256 amount, bytes memory data) external;

    /// @notice Reverts a stored call.
    /// @param callHash  The hash of the stored call.
    function revertStored(bytes32 callHash) external;
}


