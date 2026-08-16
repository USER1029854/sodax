// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;

import "@openzeppelin-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/access/Ownable2StepUpgradeable.sol";
import "@openzeppelin-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/utils/cryptography/ECDSA.sol";
import "@openzeppelin/utils/math/Math.sol";
import "@openzeppelin/token/ERC20/IERC20.sol";

import {RLPReader} from "../utils/RLPReader.sol";
import {AddressLib} from "../utils/AddressLib.sol";
import {IConnection} from "../connection/IConnection.sol";
import {Messages} from "../spokesManager/RateLimitMessage.sol";
import {IRateLimit} from "./IRateLimit.sol";

contract RateLimit is
    IRateLimit,
    Initializable,
    Ownable2StepUpgradeable,
    UUPSUpgradeable,
    PausableUpgradeable
{
    using ECDSA for bytes32;
    using RLPReader for bytes;
    using Messages for bytes;
    using AddressLib for bytes;

    struct RateLimitConfig {
        uint256 ratePerSecond; // How many tokens accumulate per second
        uint256 lastUpdated; // Last timestamp the config was updated
        uint256 available; // Currently available withdrawal tokens
        uint256 maxAvailable; // Maximum tokens that can accumulate
    }

    mapping(address => RateLimitConfig) public tokenConfigs;
    mapping(uint256 => bool) public executedMessages; // Keeps track of messages that have been executed

    address public hubAdmin; //STORE AS BYTES IN OTHER LANGUAGES
    IConnection public connection;
    address public assetManager;
    bytes public hubManager;
    uint256 public hubChainId;
    bytes[] public hubSigners;

    event TokenConfigUpdated(
        address indexed token,
        uint256 ratePerSecond,
        uint256 maxAvailableWithdrawal
    );
    event HubSignersUpdated(bytes[] hubSigners);
    event HubAdminUpdated(address hubAdmin);
    event RateLimitReset(address token);

    function initialize(
        address _assetManager,
        IConnection _connection,
        address _hubAdmin,
        bytes memory _hubManager,
        uint256 _hubChainId
    ) public initializer {
        __Ownable_init(msg.sender);
        __UUPSUpgradeable_init();
        __Pausable_init();

        assetManager = _assetManager;
        connection = _connection;
        hubAdmin = _hubAdmin;
        hubManager = _hubManager;
        hubChainId = _hubChainId;
    }

    modifier onlyAssetManager() {
        require(assetManager == msg.sender, "OnlyAssetManager");
        _;
    }

    function onlyHubAdmin(address sender) internal view {
        require(sender == hubAdmin, "OnlyHubAdmin");
    }

    function onlyHubAdminOrHubSigners(address sender) internal view {
        require(
            sender == hubAdmin || contains(hubSigners, sender),
            "OnlyHubAdminOrHubSigners"
        );
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function setAssetManager(address _assetManager) external onlyOwner {
        assetManager = _assetManager;
    }

    function setConnection(IConnection _connection) external onlyOwner {
        connection = _connection;
    }

    function setRateLimit(
        address token,
        uint256 ratePerSecond,
        uint256 maxAllowedWithdrawal
    ) internal {
        require(ratePerSecond > 0, "InvalidRateLimit");

        RateLimitConfig storage config = tokenConfigs[token];
        config.available = config.ratePerSecond == 0 ? maxAllowedWithdrawal : _computeAvailable(token);
        config.ratePerSecond = ratePerSecond;
        config.maxAvailable = maxAllowedWithdrawal;
        config.lastUpdated = block.timestamp;
        emit TokenConfigUpdated(token, ratePerSecond, maxAllowedWithdrawal);
    }

    function getAvailable(
        address token
    ) external view returns (uint256 withdrawalLimit) {
        withdrawalLimit = _computeAvailable(token);
    }

    function _computeAvailable(
        address token
    ) internal view returns (uint256 available) {
        RateLimitConfig storage config = tokenConfigs[token];
        uint256 timeElapsed = block.timestamp - config.lastUpdated;
        uint256 refill = timeElapsed * config.ratePerSecond;
        available = Math.min(config.maxAvailable, refill + config.available);
    }

    /// @notice Verify withdrawal against rate limits
    function verifyWithdraw(
        address token,
        uint256 amount
    ) external whenNotPaused onlyAssetManager {
        RateLimitConfig storage config = tokenConfigs[token];
        if (config.ratePerSecond == 0) return;
        config.available = _computeAvailable(token);
        config.lastUpdated = block.timestamp;
        require(config.available >= amount, "RateLimitExceeded");
        config.available -= amount;
    }

    /// @dev Resets the window if expired, recalculates allowed withdrawal
    function resetRateLimit(address token) internal {
        RateLimitConfig storage config = tokenConfigs[token];
        config.lastUpdated = block.timestamp;
        config.available = config.maxAvailable;
        emit RateLimitReset(token);
    }

    /// @dev Pause withdrawal with signers or admin signature
    function pause(bytes memory payload) public {
        (address senderAddr, Messages.TransferType kind,) = _verifyAndDecodePayload(payload);

        if (kind != Messages.TransferType.Pause) {
            revert("Invalid message kind for pause");
        }

        onlyHubAdminOrHubSigners(senderAddr);
        _pause();
    }

    function recvMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        uint256 connSn,
        bytes memory payload,
        bytes[] calldata signatures
    ) external {
        require(srcChainId == hubChainId, "Invalid source chain");
        require(
            keccak256(srcAddress) == keccak256(hubManager),
            "Invalid source address"
        );

        connection.verifyMessage(srcChainId,
            srcAddress,
            connSn,
            payload,
            signatures
        );

        (address senderAddr, Messages.TransferType kind, bytes memory data) = _verifyAndDecodePayload(payload);

        if (kind == Messages.TransferType.HubAdmin) {
            onlyHubAdmin(senderAddr);
            hubAdmin = Messages.decodeHubAdmin(data);
            emit HubAdminUpdated(hubAdmin);
        } else if (kind == Messages.TransferType.HubSigners) {
            onlyHubAdmin(senderAddr);
            bytes[] memory signers = Messages.decodeHubSigners(data);
            hubSigners = signers;
            emit HubSignersUpdated(signers);
        } else if (kind == Messages.TransferType.RateLimit) {
            onlyHubAdminOrHubSigners(senderAddr);
            Messages.SetRateLimit memory rateLimit = Messages.decodeRateLimit(
                data
            );
            require(rateLimit.dstChainId == connection.chainId(), "Invalid destination chain");
            setRateLimit(
                rateLimit.token.toAddress(),
                rateLimit.ratePerSecond,
                rateLimit.maxAvailableWithdraw
            );
        } else if (kind == Messages.TransferType.ResetRateLimit) {
            onlyHubAdminOrHubSigners(senderAddr);
            Messages.ResetRateLimit memory reset = Messages.decodeResetRateLimit(data);
            require(reset.dstChainId == connection.chainId(), "Invalid destination chain");
            resetRateLimit(reset.token.toAddress());
        } else if (kind == Messages.TransferType.Pause) {
            onlyHubAdminOrHubSigners(senderAddr);
            _pause();
        } else {
            revert("Invalid message kind");
        }
    }

    function _verifyAndDecodePayload(bytes memory payload) internal returns 
    (address senderAddr, Messages.TransferType kind, bytes memory data) {
        Messages.Payload memory hubPayload = payload.decodePayload();
        senderAddr = keccak256(hubPayload.data).recover(hubPayload.signature);
        uint256 deadline;
        (kind, deadline, data) = Messages.decodeMessage(hubPayload.data);

        if (deadline < block.timestamp) {
            revert("MessageExpired");
        }
        if (executedMessages[deadline]) {
            revert("MessageAlreadyExecuted");
        }
        executedMessages[deadline] = true;
    }

    function contains(
        bytes[] memory array,
        address addr
    ) internal pure returns (bool) {
        for (uint i = 0; i < array.length; i++) {
            if (array[i].toAddress() == addr) {
                return true;
            }
        }
        return false;
    }

    function getHubSigners() external view returns (bytes[] memory) {
        return hubSigners;
    }

    function balanceOf(address token) internal view returns (uint256) {
        if (token == address(0)) return assetManager.balance;
        else return IERC20(token).balanceOf(assetManager);
    }

    /// @dev Required by UUPS upgradeable
    function _authorizeUpgrade(address) internal override onlyOwner {}

    function getImplementation() external view returns (address) {
        return ERC1967Utils.getImplementation();
    }
}
