// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import '@openzeppelin-upgradeable/proxy/utils/Initializable.sol';
import '@openzeppelin-upgradeable/token/ERC20/ERC20Upgradeable.sol';
import '@openzeppelin-upgradeable/proxy/utils/UUPSUpgradeable.sol';
import '@openzeppelin-upgradeable/access/OwnableUpgradeable.sol';

import '@contracts/utils/FeeM.sol';

interface IAssetToken {
    // Mint tokens to a specific address
    function mintTo(address to, uint256 amount) external;

    // Burn tokens from a specific address
    function burnFrom(address from, uint256 amount) external;
}

contract AssetToken is ERC20Upgradeable, UUPSUpgradeable, OwnableUpgradeable, IAssetToken, FeeM { 
    function initialize(string memory name, string memory symbol) public initializer {
        __ERC20_init(name, symbol);
        __Ownable_init(msg.sender);
    }

    // Authorization for UUPS upgradability
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    function getImplementation() external view returns (address) {
        return ERC1967Utils.getImplementation();
    }

    // Mint tokens to a specific address
    function mintTo(address to, uint256 amount) external override onlyOwner {
        _mint(to, amount);
    }

    // Burn tokens from a specific address
    function burnFrom(address from, uint256 amount) external override onlyOwner {
        _burn(from, amount);
    }

    function decimals() public view override returns (uint8) {
        return 0;
    }
}
