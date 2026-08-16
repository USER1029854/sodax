// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;
pragma abicoder v2;

import '@openzeppelin-upgradeable/proxy/utils/Initializable.sol';
import '@openzeppelin-upgradeable/access/Ownable2StepUpgradeable.sol';
import '@openzeppelin-upgradeable/proxy/utils/UUPSUpgradeable.sol';
import 'openzeppelin-contracts/contracts/proxy/ERC1967/ERC1967Proxy.sol';

import {IConnection} from '../connection/IConnection.sol';
import {IWalletFactory} from '../wallet/IWalletFactory.sol';
import {IWallet} from '../wallet/IWallet.sol';
import {IAssetToken, AssetToken} from './AssetToken.sol';
import {IAssetManager} from './IAssetManager.sol';
import {Transfer, TransferLib} from './TransferLib.sol';
import '@contracts/utils/AddressLib.sol';
import '@contracts/utils/FeeM.sol';

contract AssetManager is
    Initializable,
    Ownable2StepUpgradeable,
    UUPSUpgradeable,
    IAssetManager,
    FeeM
{
    using TransferLib for Transfer;
    using TransferLib for bytes;
    using AddressLib for bytes;
    using AddressLib for address;

    event HookFailed(address wallet, string reason);

    /// @notice Emitted on outbound transfers for chains served by the MPC relay.
    /// @dev The MPC relay backend watches for this event instead of a connection message.
    event BridgeRequest(uint256 indexed dstChainId, bytes dstAddress, bytes payload);
    event MpcCallerSet(address indexed caller, bool allowed);

    IConnection public connection;
    IWalletFactory public walletFactory;
    address public assetImplementation;
    mapping(uint256 => bytes) public spokeAssetManager;
    mapping(uint256 => mapping(bytes => address)) public assets;
    mapping(address => AssetInfo) public override assetInfo;

    // --- MPC relay support (appended: preserves upgradeable storage layout) ---

    /// @dev Deprecated single mpcCaller slot, kept to preserve the storage layout.
    address private __deprecated_mpcCaller;
    /// @notice Per-deposit replay protection for the MPC relay path.
    mapping(bytes32 => bool) public processedDeposits;
    /// @notice Relay backend serving each spoke chain. Defaults to Connection (legacy).
    mapping(uint256 => RelayMode) public relayMode;
    /// @notice Authorized callers for the MPC relay inbound path.
    mapping(address => bool) public override isMpcCaller;

    /// @dev Restricts a call to an authorized MPC relay caller.
    modifier onlyMpcCaller() {
        require(isMpcCaller[msg.sender], 'Not MPC caller');
        _;
    }

    /// @dev UUPS requires this function to restrict upgrades to authorized accounts.
    function _authorizeUpgrade(
        address newImplementation
    ) internal override onlyOwner {}

    /// @notice Grants or revokes an MPC relay caller. Must be called by owner after upgrade.
    function setMpcCaller(address caller, bool allowed) external override onlyOwner {
        require(caller != address(0), 'Invalid MPC caller address');
        isMpcCaller[caller] = allowed;
        emit MpcCallerSet(caller, allowed);
    }

    /// @notice Locks a spoke chain to a specific relay backend.
    /// @dev MPC mode is only honored for chains explicitly set here.
    function setRelayMode(uint256 chainId, RelayMode mode) external override onlyOwner {
        relayMode[chainId] = mode;
    }

    function initialize(
        IConnection _connection,
        IWalletFactory _walletFactory,
        address _assetImplementation
    ) public initializer {
        __Ownable_init(msg.sender);
        __UUPSUpgradeable_init();

        connection = _connection;
        walletFactory = _walletFactory;
        assetImplementation = _assetImplementation;
    }

    function getImplementation() external view returns (address) {
        return ERC1967Utils.getImplementation();
    }

    function deployAsset(uint256 chainID, bytes memory addr) external override {
        require(
            spokeAssetManager[chainID].length != 0,
            'Chain is not configured'
        );
        require(assets[chainID][addr] == address(0), 'Asset already exists');

        ERC1967Proxy proxy = new ERC1967Proxy(
            assetImplementation,
            abi.encodeWithSelector(AssetToken.initialize.selector, '', '')
        );
        assets[chainID][addr] = address(proxy);
        assetInfo[address(proxy)] = AssetInfo(chainID, addr);
    }

    function configureAssetManager(
        uint256 chainID,
        bytes memory addr
    ) external override onlyOwner {
        spokeAssetManager[chainID] = addr;
    }

    function setAssetImpl(
        address impl
    ) external onlyOwner {
        assetImplementation = impl;
    }

    function upgradeToken(
        uint256 chainID,
        bytes memory addr,
        address impl
    ) external override onlyOwner {
        UUPSUpgradeable(assets[chainID][addr]).upgradeToAndCall(impl, '');
    }

    function overrideToken(
        uint256 chainID,
        bytes memory addr,
        address asset
    ) external override onlyOwner {
        address current = assets[chainID][addr];
        delete assetInfo[current];
        assets[chainID][addr] = asset;
        assetInfo[asset] = AssetInfo(chainID, addr);
    }

    /// @notice Receives and processes a verified cross-chain message.
    /// @param srcChainId The chain ID of the originating chain.
    /// @param srcAddress The address of the sender on the originating chain.
    /// @param connSn The unique identifier for the message.
    /// @param payload The encoded payload containing call data.
    /// @param signatures An array of signatures for verifying the message.
    function recvMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        uint256 connSn,
        bytes memory payload,
        bytes[] calldata signatures
    ) external override {
        require(
            relayMode[srcChainId] == RelayMode.Connection,
            'Chain not served by connection relay'
        );
        connection.verifyMessage(
            srcChainId,
            srcAddress,
            connSn,
            payload,
            signatures
        );
        _processMessage(srcChainId, srcAddress, payload, false);
    }

    /// @notice Receives and processes a message from the MPC relay.
    /// @dev Authorized MPC callers only; replay-protected via processedDeposits.
    ///      Only honored for chains locked to RelayMode.MPC.
    /// @param srcChainId The chain ID of the originating chain.
    /// @param depositId Off-chain deposit identifier hash, used for replay protection.
    /// @param srcAddress The address of the sender on the originating chain.
    /// @param payload The encoded payload containing call data.
    function recvMessage(
        uint256 srcChainId,
        bytes32 depositId,
        bytes calldata srcAddress,
        bytes memory payload
    ) external override onlyMpcCaller {
        require(
            relayMode[srcChainId] == RelayMode.MPC,
            'Chain not served by MPC relay'
        );
        require(!processedDeposits[depositId], 'Deposit already processed');
        processedDeposits[depositId] = true;
        _processMessage(srcChainId, srcAddress, payload, false);
    }

    /// @notice Simulates recvMessage without signature verification (view function)
    /// @dev This function will always revert at the end to prevent actual state changes
    /// @param srcChainId The chain ID of the originating chain
    /// @param srcAddress The address of the sender on the originating chain
    /// @param payload The encoded payload containing call data
    function simulateRecvMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        bytes memory payload
    ) external {
        _processMessage(srcChainId, srcAddress, payload, true);
        revert('Simulation completed');
    }

    function _processMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        bytes memory payload,
        bool simulation
    ) internal {
        // Verify the message using the connection contract
        require(
            keccak256(srcAddress) == keccak256(spokeAssetManager[srcChainId])
        );

        Transfer memory _transfer = payload.decode();

        address token = assets[srcChainId][_transfer.token];
        address toAddress = _transfer.to.toAddress();
        IAssetToken(token).mintTo(toAddress, _transfer.amount);

        if (_transfer.data.length == 0) {
            return;
        }

        address wallet = walletFactory.getWallet(srcChainId, _transfer.from);
        try IWallet(wallet).assetManagerHook(token, _transfer.from, toAddress, _transfer.amount, _transfer.data) {
            return;
        } catch Error(string memory reason) {
            if (simulation) {
                revert(reason);
            }

            emit HookFailed(wallet, reason);
        } catch (bytes memory) {
            string memory reason = "unknown reason";
            if (simulation) {
                revert(reason);
            }
            
            emit HookFailed(wallet, reason);
        }
    }

    function transfer(
        address token,
        bytes calldata to,
        uint256 amount,
        bytes calldata data
    ) external payable override {
        AssetInfo memory info = assetInfo[token];
        IAssetToken(token).burnFrom(msg.sender, amount);

        Transfer memory _transfer = Transfer(
            info.spokeAddress,
            msg.sender.toBytes(),
            to,
            amount,
            data
        );

        bytes memory manager = spokeAssetManager[info.chainID];
        if (relayMode[info.chainID] == RelayMode.MPC) {
            // MPC relay carries no on-chain fee; the backend watches BridgeRequest.
            require(msg.value == 0, 'No fee for MPC relay');
            emit BridgeRequest(info.chainID, manager, _transfer.encode());
        } else {
            connection.sendMessage{value: msg.value}(
                info.chainID,
                manager,
                _transfer.encode()
            );
        }
    }
}
