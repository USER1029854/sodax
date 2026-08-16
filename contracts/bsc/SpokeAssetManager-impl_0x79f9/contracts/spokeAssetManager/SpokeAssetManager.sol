// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;
pragma abicoder v2;

import "@openzeppelin-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/access/Ownable2StepUpgradeable.sol";
import "@openzeppelin-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/token/ERC20/IERC20.sol";
import "@openzeppelin/token/ERC20/utils/SafeERC20.sol";

import {IConnection} from "../connection/IConnection.sol";
import {Transfer, TransferLib} from "../assetManager/TransferLib.sol";
import {AddressLib} from "../utils/AddressLib.sol";
import {IRateLimit} from "./IRateLimit.sol";
import {ISpokeAssetManager} from "./ISpokeAssetManager.sol";

contract SpokeAssetManager is Initializable, Ownable2StepUpgradeable, UUPSUpgradeable, ISpokeAssetManager {
    using TransferLib for Transfer;
    using TransferLib for bytes;
    using AddressLib for bytes;
    using AddressLib for address;
    using SafeERC20 for IERC20;

    IConnection public connection;
    IRateLimit public rateLimit;
    bytes public hubAssetManager;
    uint256 public hubChainId;

    address public constant NATIVE_TOKEN = address(0);

    event RateLimitUpdated(address oldRateLimit, address newRateLimit);
    event ConnectionUpdated(address oldConnection, address newConnection);
    error InsufficientValue();
    error TransferFailed();

    /// @dev UUPS requires this function to restrict upgrades to authorized accounts.
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    function getImplementation() external view returns (address) {
        return ERC1967Utils.getImplementation();
    }

    function initialize(
        IConnection _connection,
        IRateLimit _rateLimit,
        bytes memory _hubAssetManager,
        uint256 _hubChainId
    ) public initializer {
        __Ownable_init(msg.sender);
        __UUPSUpgradeable_init();

        connection = _connection;
        rateLimit = _rateLimit;
        hubAssetManager = _hubAssetManager;
        hubChainId = _hubChainId;
    }

    function setRateLimit(IRateLimit _rateLimit) external onlyOwner {
        emit RateLimitUpdated(address(rateLimit), address(_rateLimit));
        rateLimit = _rateLimit;
    }

    function setConnection(IConnection _connection) external onlyOwner {
        emit ConnectionUpdated(address(connection), address(_connection));
        connection = _connection;
    }

    function transfer(
        address token,
        bytes calldata to,
        uint256 amount,
        bytes calldata data
    ) external payable override {
        if (token == NATIVE_TOKEN) {
            if (msg.value < amount) revert InsufficientValue();
            
            // For native token transfers, the amount is already in the contract via msg.value
        } else {
            // For ERC20 tokens, transfer them to this contract
            IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        }

        // Construct and send transfer message to hub
        Transfer memory _transfer = Transfer(
            token.toBytes(),
            msg.sender.toBytes(),
            to,
            amount,
            data
        );

        // For native token transfers, forward only the excess msg.value as fee
        uint256 messageFee = token == NATIVE_TOKEN ? msg.value - amount : msg.value;
        
        connection.sendMessage{value: messageFee}(
            hubChainId,
            hubAssetManager,
            _transfer.encode()
        );

    }
    
    function recvMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        uint256 _connSn,
        bytes memory _payload,
        bytes[] calldata signatures
    ) external override {
        // Verify message is from hub
        require(srcChainId == hubChainId, "Invalid source chain");
        require(keccak256(srcAddress) == keccak256(hubAssetManager), "Invalid source address");
        
        // Verify message through connection
        connection.verifyMessage(srcChainId, srcAddress, _connSn, _payload, signatures);

        // Process transfer
        Transfer memory _transfer = _payload.decode();
        address token = _transfer.token.toAddress();
        address recipient = _transfer.to.toAddress();

        // Check rate limits before withdrawal
        rateLimit.verifyWithdraw(token, _transfer.amount);

        // Release tokens to recipient
        if (token == NATIVE_TOKEN) {
            (bool success, ) = recipient.call{value: _transfer.amount}("");
            if (!success) revert TransferFailed();
        } else {
            IERC20(token).safeTransfer(recipient, _transfer.amount);
        }
    }
} 