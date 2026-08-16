// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IConnection} from '../connection/IConnection.sol';
import {IWalletFactory} from './IWalletFactory.sol';
import {IWallet} from './IWallet.sol';
import '@contracts/utils/FeeM.sol';
import {IAssetManager} from '@contracts/assetManager/IAssetManager.sol';

/// @title Wallet Contract
/// @notice A wallet contract that can execute arbitrary contract calls based on verified messages.
/// @dev This contract interacts with a factory and connection for verification and address mapping.
contract Wallet is IWallet, FeeM {

    /// @notice Factory contract for wallet creation and management.
    IWalletFactory public immutable factory;

    /// @notice Connection contract for cross-chain message verification.
    IConnection public immutable connection;

    /// @notice The address of the Asset Manager allowed to invoke calls on behalf of a user on token transfers.
    address public immutable assetManager;

    event CallStored(bytes32 indexed callHash);
    event StoredCallReverted(bytes32 indexed callHash);

    mapping(bytes32 => bool) public storedCalls;
    mapping(bytes32 => TransferData) public transferStructs;
    /// @notice Per-message replay protection for the MPC relay path.
    mapping(bytes32 => bool) public processedMessages;

    /// @dev Restricts a call to an MPC relay caller authorized on the AssetManager.
    modifier onlyMpcCaller() {
        require(IAssetManager(assetManager).isMpcCaller(msg.sender), 'Only MPC caller is allowed');
        _;
    }

    /// @notice Initializes the wallet contract.
    /// @param _factory The address of the wallet factory contract.
    /// @param _connection The address of the connection contract for message verification.
    /// @param _assetManager The address of the asset manager contract.
    constructor(IWalletFactory _factory, IConnection _connection, address _assetManager) {
        require(address(_factory) != address(0), 'Invalid factory address');
        require(address(_connection) != address(0), 'Invalid connection address');
        require(_assetManager != address(0), 'Invalid asset manager address');

        factory = _factory;
        connection = _connection;
        assetManager = _assetManager;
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
    ) external override {
        // Verify the message using the connection contract
        connection.verifyMessage(srcChainId, srcAddress, _connSn, _payload, signatures);

        // Ensure the caller address matches the expected wallet address from the factory
        require(
            address(this) == factory.getWallet(srcChainId, srcAddress),
            'Mismatched address and caller'
        );

        // Execute the calls described in the payload
        try this.executeCalls(_payload) {} catch (bytes memory) {}
    }

    /// @notice Receives and processes a message from the MPC relay.
    /// @dev Authorized MPC callers only; replay-protected via processedMessages.
    ///      Only honored for chains locked to RelayMode.MPC on the AssetManager.
    /// @param srcChainId The chain ID of the originating chain.
    /// @param messageId Off-chain message identifier hash, used for replay protection.
    /// @param srcAddress The address of the sender on the originating chain.
    /// @param _payload The encoded payload containing call data.
    function recvMessage(
        uint256 srcChainId,
        bytes32 messageId,
        bytes calldata srcAddress,
        bytes memory _payload
    ) external override onlyMpcCaller {
        // Scope the MPC relay to the chains it actually serves. Without this an MPC
        // caller authorized for one chain could drive wallets for every other chain,
        // including those served by the connection relay.
        require(
            IAssetManager(assetManager).relayMode(srcChainId) == IAssetManager.RelayMode.MPC,
            'Chain not served by MPC relay'
        );

        // Ensure this wallet is the expected wallet for the sender
        require(
            address(this) == factory.getWallet(srcChainId, srcAddress),
            'Mismatched address and caller'
        );

        require(!processedMessages[messageId], 'Message already processed');
        processedMessages[messageId] = true;

        // Execute the calls described in the payload
        try this.executeCalls(_payload) {} catch (bytes memory) {}
    }

    /// @notice Allows the asset manager to execute calls on behalf of the wallet.
    function assetManagerHook(address token, bytes memory from, address to, uint256 amount, bytes memory data) external override {
        // Restrict access to the asset manager
        require(msg.sender == assetManager, 'Only AssetManager is allowed');

        if (data.length == 32 && to == address(this)) {
            transferStructs[bytesToBytes32(data)] = TransferData(token, from, to, amount, data);
        }
        this.executeCalls(data);
    }

/// @notice Reverts a previously stored call by refunding the associated transfer.
/// @param callHash The hash identifying the stored call and transfer.
    function revertStored(bytes32 callHash) external {
        require(storedCalls[callHash], 'Call has not been stored');
        delete storedCalls[callHash];
        TransferData memory transfer = transferStructs[callHash];
        require(transferStructs[callHash].amount > 0, 'Transfer amount is zero');
        delete transferStructs[callHash];
        // Refund the transfer back to the original sender via the AssetManager
        IAssetManager(assetManager).transfer(transfer.token, transfer.from, transfer.amount, '');
        emit StoredCallReverted(callHash);
    }


    /// @notice Executes multiple contract calls described in the input data.
    /// @dev Decodes the input data into an array of ContractCall structs and executes them sequentially.
    /// @param data The encoded data containing an array of ContractCall structs.
    function executeCalls(bytes memory data) external {
        require(msg.sender == address(this), 'Only this contract can execute calls');
        if (data.length == 32) {
            bytes32 callHash = bytesToBytes32(data);
            storedCalls[callHash] = true;
            emit CallStored(callHash);
            return;
        }

        // Decode the input data into an array of ContractCall structs
        ContractCall[] memory contractCalls = abi.decode(data, (ContractCall[]));

        // Iterate over the array and execute each call
        for (uint256 i = 0; i < contractCalls.length; i++) {
            executeInner(contractCalls[i].addr, contractCalls[i].value, contractCalls[i].data);
        }
    }


    function executeStored(bytes memory calls) external {
        require(storedCalls[keccak256(calls)], 'Calls do not match stored calls');
        delete storedCalls[keccak256(calls)];
        delete transferStructs[keccak256(calls)];
        try this.executeCalls(calls) {} catch (bytes memory) {}
    }

    /// @notice Performs a single arbitrary call to a specified target.
    /// @param target The address of the contract or account to call.
    /// @param value The amount of Ether to send with the call.
    /// @param data The calldata to send with the call.
    function executeInner(address target, uint256 value, bytes memory data) internal {
        // Perform the call and check the result
        (bool success, ) = target.call{value: value}(data);
        require(success, 'External call failed');
    }

    /// @notice Simulates recvMessage without signature verification (view function)
    /// @dev This function will always revert at the end to prevent actual state changes
    /// @param srcChainId The chain ID of the originating chain
    /// @param srcAddress The address of the sender on the originating chain
    /// @param _payload The encoded payload containing call data
    function simulateRecvMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        bytes memory _payload
    ) external {
        // Ensure the caller address matches the expected wallet address from the factory
        require(
            address(this) == factory.getWallet(srcChainId, srcAddress),
            'Mismatched address and caller'
        );

        // Execute the calls described in the payload
        this.executeCalls(_payload);

        // Always revert to prevent state changes
        revert('Simulation completed');
    }

    function bytesToBytes32(bytes memory source) private pure returns (bytes32 result) {
        if (source.length == 0) {
            return 0x0;
        }
        assembly {
            result := mload(add(source, 32))
        }
    }

}
