// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import '@openzeppelin/token/ERC20/IERC20.sol';
import './IRateLimits.sol';

/**
 * @title IVaultToken
 * @notice Interface for the VaultToken contract which manages wrapped token deposits and withdrawals
 * @dev This interface defines the core functionality for managing token deposits, withdrawals,
 * and fee collection in a vault system. It supports multiple underlying tokens with configurable
 * fees and deposit limits.
 */
interface IVaultToken is IERC20 {
    /**
     * @notice Structure containing information about supported tokens
     * @param decimals Number of decimals for the underlying token
     * @param depositFee Fee charged on deposits in basis points (e.g., 50 = 0.5%)
     * @param withdrawalFee Fee charged on withdrawals in basis points
     * @param maxDeposit Maximum allowable cumulative deposit for this token
     * @param isSupported Whether the token is currently supported
     */
    struct TokenInfo {
        uint8 decimals;
        uint256 depositFee;
        uint256 withdrawalFee;
        uint256 maxDeposit;
        bool isSupported;
    }

    /**
     * @notice Emitted when a new token is added to the vault
     * @param token Address of the added token
     * @param decimals Number of decimals for the token
     * @param depositFee Deposit fee in basis points
     * @param withdrawalFee Withdrawal fee in basis points
     * @param maxDeposit Maximum allowable deposit
     */
    event TokenAdded(
        address indexed token,
        uint8 decimals,
        uint256 depositFee,
        uint256 withdrawalFee,
        uint256 maxDeposit
    );

    /**
     * @notice Emitted when a token is removed from the vault
     * @param token Address of the removed token
     */
    event TokenRemoved(address indexed token);

    /**
     * @notice Emitted when token parameters are updated
     * @param token Address of the updated token
     * @param depositFee New deposit fee in basis points
     * @param withdrawalFee New withdrawal fee in basis points
     * @param maxDeposit New maximum allowable deposit
     */
    event TokenUpdated(
        address indexed token,
        uint256 depositFee,
        uint256 withdrawalFee,
        uint256 maxDeposit
    );

    /**
     * @notice Emitted when the fee recipient address is changed
     * @param oldRecipient Previous fee recipient address
     * @param newRecipient New fee recipient address
     */
    event FeeRecipientChanged(address oldRecipient, address newRecipient);


    /**
     * @notice Emitted when a Tokens are added to the vault for cross chain usage
     * @param token Address of the token
     * @param amount Amount of the credit line
     */
    event TokensAdded(address indexed token, uint256 amount);

    /**
     * @notice Initializes the vault token contract
     * @param name Name of the vault token
     * @param symbol Symbol of the vault token
     * @param _feeRecipient Address that will receive collected fees
     * @param _rateLimits Address of the rate limits contract
     */
    function initialize(
        string memory name,
        string memory symbol,
        address _feeRecipient,
        IRateLimits _rateLimits
    ) external;

    /**
     * @notice Adds a new supported token to the vault
     * @param token Address of the token to add
     * @param decimals Number of decimals for the token
     * @param depositFee Deposit fee in basis points
     * @param withdrawalFee Withdrawal fee in basis points
     * @param maxDeposit Maximum allowable deposit
     */
    function addSupportedToken(
        address token,
        uint8 decimals,
        uint256 depositFee,
        uint256 withdrawalFee,
        uint256 maxDeposit
    ) external;

    /**
     * @notice Removes a token from the supported tokens list
     * @param token Address of the token to remove
     */
    function removeSupportedToken(address token) external;

    /**
     * @notice Updates parameters for a supported token
     * @param token Address of the token to update
     * @param depositFee New deposit fee in basis points
     * @param withdrawalFee New withdrawal fee in basis points
     * @param maxDeposit New maximum allowable deposit
     */
    function updateToken(
        address token,
        uint256 depositFee,
        uint256 withdrawalFee,
        uint256 maxDeposit
    ) external;

    /**
     * @notice Deposits underlying tokens and mints vault tokens
     * @param token Address of the token to deposit
     * @param amount Amount of tokens to deposit
     */
    function deposit(address token, uint256 amount) external;

    /**
     * @notice Deposits underlying tokens without minting vault tokens used for creating cross chain credit lines
     * @param token Address of the token to deposit
     * @param amount Amount of tokens to deposit
     */
    function depositAndBurn(address token, uint256 amount) external;

    /**
     * @notice Withdraws underlying tokens by burning vault tokens
     * @param token Address of the token to withdraw
     * @param amount Amount of vault tokens to burn
     */
    function withdraw(address token, uint256 amount) external;

    /**
     * @notice Returns information about all supported tokens and their reserves
     * @return tokens Array of supported token addresses
     * @return infos Array of TokenInfo structs
     * @return reserves Array of current token balances in the vault
     */
    function getAllTokenInfo()
        external
        view
        returns (
            address[] memory tokens,
            TokenInfo[] memory infos,
            uint256[] memory reserves
        );

    /**
     * @notice Returns the current reserves for all supported tokens
     * @return tokens Array of supported token addresses
     * @return balances Array of current token balances in the vault
     */
    function getVaultReserves()
        external
        view
        returns (address[] memory tokens, uint256[] memory balances);

    /**
     * @notice Sets a new fee recipient address
     * @param _feeRecipient New fee recipient address
     */
    function setFeeRecipient(address _feeRecipient) external;

    /**
     * @notice Updates the maximum deposit limit for a token
     * @param token Address of the token to update
     * @param maxDeposit New maximum deposit limit
     */
    function setMaxDeposit(address token, uint256 maxDeposit) external;
} 