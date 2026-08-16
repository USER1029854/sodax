// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

interface IWalletFactory {
    // Events
    event Deployed(uint256 indexed chainId, bytes indexed spokeAddress, address deployedAddress);
    
    // Function signatures
    /// @notice Updates the wallet implementation contract address
    /// @param _newWalletImplementation The address of the new wallet implementation contract
    function updateWalletImplementation(address _newWalletImplementation) external;

    /// @notice Derive the address of a contract deployed with CREATE3
    /// @param chainId chainId of address
    /// @param user User's address on the specified chain
    /// @return computedAddress The derived contract address
    function getWallet(uint256 chainId, bytes calldata user) external returns (address computedAddress);

    /// @notice Deploy a contract deterministically with CREATE3
    /// @param salt Unique salt to differentiate deployments
    /// @return deployedAddress Address of the deployed contract
    function deploy(bytes32 salt) external returns (address deployedAddress);

    /// @notice Derive the address of a contract deployed with CREATE3
    /// @param chainId chainId of address
    /// @param user User's address on the specified chain
    /// @return computedAddress The derived contract address
    function getDeployedAddress(uint256 chainId, bytes calldata user) external view returns (address computedAddress);
}
