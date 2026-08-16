// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;

interface IAssetManager {
    struct AssetInfo {
        uint256 chainID;
        bytes spokeAddress;
    }

    /// @notice Relay backend serving a given spoke chain.
    /// @dev Connection is the default (legacy IConnection multi-sig path);
    ///      MPC is the NEAR Chain Signatures path gated to authorized MPC callers.
    enum RelayMode {
        Connection,
        MPC
    }

    function isMpcCaller(address caller) external view returns (bool);

    /// @notice Relay backend a given spoke chain is locked to.
    function relayMode(uint256 chainId) external view returns (RelayMode);

    function setMpcCaller(address caller, bool allowed) external;

    function setRelayMode(uint256 chainId, RelayMode mode) external;

    function deployAsset(uint256 chainID, bytes memory addr) external;

    function configureAssetManager(uint256 chainID, bytes memory addr) external;

    function upgradeToken(uint256 chainID, bytes memory addr, address impl) external;

    function overrideToken(uint256 chainID, bytes memory addr, address asset) external;

    function assetInfo(address asset) external view returns (uint256 chainID, bytes memory spokeAddress);

    function recvMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        uint256 connSn,
        bytes memory payload,
        bytes[] calldata signatures
    ) external;

    /// @notice Receives a message from the MPC relay (NEAR Chain Signatures).
    /// @param srcChainId The chain ID of the originating chain.
    /// @param depositId Off-chain deposit identifier hash, used for replay protection.
    /// @param srcAddress The address of the sender on the originating chain.
    /// @param payload The encoded transfer payload.
    function recvMessage(
        uint256 srcChainId,
        bytes32 depositId,
        bytes calldata srcAddress,
        bytes memory payload
    ) external;

    function transfer(
        address token,
        bytes calldata to,
        uint256 amount,
        bytes calldata data
    ) external payable;


}
