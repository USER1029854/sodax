// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import '@openzeppelin/proxy/beacon/IBeacon.sol';
import '@openzeppelin-upgradeable/access/Ownable2StepUpgradeable.sol';
import '@openzeppelin-upgradeable/proxy/utils/UUPSUpgradeable.sol';
import '@openzeppelin-upgradeable/proxy/utils/Initializable.sol';

import './MinimalWalletProxy.sol';
import './IWalletFactory.sol';
import {CREATE3} from 'solmate/utils/CREATE3.sol';
import {console} from 'forge-std/console.sol';

contract WalletFactory is Initializable, Ownable2StepUpgradeable, UUPSUpgradeable, IBeacon, IWalletFactory {
    address public implementation;

    /// @notice Initializes the contract, setting the initial implementation and owner
    /// @param _initialWalletImplementation The address of the initial implementation contract
    function initialize(address _initialWalletImplementation) public initializer {
        __Ownable_init(msg.sender);
        __UUPSUpgradeable_init();

        implementation = _initialWalletImplementation;
    }

    /// @notice Required by UUPSUpgradeable to authorize upgrades
    /// @param newImplementation Address of the new implementation contract
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    function getImplementation() external view returns (address) {
        return ERC1967Utils.getImplementation();
    }
    
    /// @notice Updates the wallet implementation contract address
    /// @param _newWalletImplementation The address of the new wallet implementation contract
    function updateWalletImplementation(address _newWalletImplementation) external onlyOwner {
        implementation = _newWalletImplementation;
    }

    /// @notice Derive the address of a contract deployed with CREATE3
    /// @param chainId chainId of address
    /// @param user Users address on specified chain
    /// @return computedAddress The derived contract address
    function getWallet(uint256 chainId, bytes calldata user) external override returns (address computedAddress) {
        // hash salt with the deployer address to give each deployer its own namespace
        bytes32 salt = keccak256(abi.encodePacked(address(this), chainId, user));
        computedAddress = CREATE3.getDeployed(salt);
        if (computedAddress.code.length <= 0) {
            computedAddress = this.deploy(salt);
            emit Deployed(chainId, user, computedAddress);
        }

        return computedAddress;
    }

    /// @notice Deploy a contract deterministically with CREATE3
    /// @param salt Unique salt to differentiate deployments
    /// @return deployedAddress Address of the deployed contract
    function deploy(bytes32 salt) public override returns (address deployedAddress) {
        require(msg.sender == address(this), 'Can only be called by self');

        bytes memory bytecode = abi.encodePacked(
            type(MinimalWalletProxy).creationCode,
            abi.encode(address(this))
        );

        deployedAddress = CREATE3.deploy(salt, bytecode, 0);
    }

    /// @notice Derive the address of a contract deployed with CREATE3
    /// @param chainId chainId of address
    /// @param user Users address on specified chain
    /// @return computedAddress The derived contract address
    function getDeployedAddress(uint256 chainId, bytes calldata user) external view override returns (address computedAddress) {
        bytes32 salt = keccak256(abi.encodePacked(address(this), chainId, user));
        computedAddress = CREATE3.getDeployed(salt);
    }
}
