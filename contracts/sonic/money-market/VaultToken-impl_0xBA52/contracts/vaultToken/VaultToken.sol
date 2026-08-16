// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import '@openzeppelin-upgradeable/token/ERC20/ERC20Upgradeable.sol';
import '@openzeppelin/token/ERC20/utils/SafeERC20.sol';
import '@openzeppelin-upgradeable/proxy/utils/Initializable.sol';
import '@openzeppelin-upgradeable/access/Ownable2StepUpgradeable.sol';
import '@openzeppelin-upgradeable/proxy/utils/UUPSUpgradeable.sol';
import './IRateLimits.sol';
import './IVaultToken.sol';
import '@contracts/utils/FeeM.sol';
/**
 * @title VaultToken
 * @notice Implementation of the vault token contract that manages wrapped token deposits and withdrawals
 * @dev This contract allows users to deposit underlying tokens and receive wrapped vault tokens in return.
 * It supports multiple underlying tokens with configurable fees and deposit limits. The contract is
 * upgradeable and uses UUPS pattern for upgrades.
 */
contract VaultToken is IVaultToken, ERC20Upgradeable, UUPSUpgradeable, Ownable2StepUpgradeable, FeeM {
    using SafeERC20 for IERC20;

    // Kept for storage compatibility
    address public xTokenManager;
    mapping(uint256 => mapping(bytes => uint256)) public maxDebit;
    mapping(uint256 => mapping(bytes => uint256)) public currentDebit;


    mapping(address => TokenInfo) public tokenInfo;
    address[] public supportedTokens;
    uint256 public constant FEE_DENOMINATOR = 10000; // Basis points denominator (10000 = 100%)

    address public feeRecipient; // Address to receive claimable fees
    IRateLimits public rateLimits;

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /// @inheritdoc IVaultToken
    function initialize(
        string memory name,
        string memory symbol,
        address _feeRecipient,
        IRateLimits _rateLimits
    ) public initializer {
        __ERC20_init(name, symbol);
        __Ownable_init(msg.sender);
        __UUPSUpgradeable_init();
        feeRecipient = _feeRecipient;
        rateLimits = _rateLimits;
    }



    /**
     * @notice Authorizes an upgrade to a new implementation
     * @param newImplementation Address of the new implementation contract
     * @dev Only callable by the contract owner
     */
    function _authorizeUpgrade(
        address newImplementation
    ) internal override onlyOwner {}

    /**
     * @notice Returns the current implementation address
     * @return Address of the current implementation
     */
    function getImplementation() external view returns (address) {
        return ERC1967Utils.getImplementation();
    }

    /**
     * @notice Updates token balances and rate limits
     * @param from Address sending tokens
     * @param to Address receiving tokens
     * @param value Amount of tokens being transferred
     */
    function _update(
        address from,
        address to,
        uint256 value
    ) internal override {
        super._update(from, to, value);
        rateLimits.update(
            from,
            to,
            balanceOf(from),
            balanceOf(to),
            value,
            totalSupply()
        );
    }

    /// @inheritdoc IVaultToken
    function addSupportedToken(
        address token,
        uint8 decimals,
        uint256 depositFee,
        uint256 withdrawalFee,
        uint256 maxDeposit
    ) external onlyOwner {
        require(!tokenInfo[token].isSupported, 'Token already supported');
        require(depositFee <= FEE_DENOMINATOR, 'Invalid deposit fee');
        require(withdrawalFee <= FEE_DENOMINATOR, 'Invalid withdrawal fee');

        tokenInfo[token] = TokenInfo({
            decimals: decimals,
            depositFee: depositFee,
            withdrawalFee: withdrawalFee,
            maxDeposit: maxDeposit,
            isSupported: true
        });
        supportedTokens.push(token);
        emit TokenAdded(token, decimals, depositFee, withdrawalFee, maxDeposit);
    }

    /// @inheritdoc IVaultToken
    function removeSupportedToken(address token) external onlyOwner {
        require(tokenInfo[token].isSupported, 'Token not supported');
        delete tokenInfo[token];
        for (uint256 i = 0; i < supportedTokens.length; i++) {
            if (supportedTokens[i] == token) {
                supportedTokens[i] = supportedTokens[supportedTokens.length - 1];
                supportedTokens.pop();
                break;
            }
        }
        emit TokenRemoved(token);
    }

    /// @inheritdoc IVaultToken
    function updateToken(
        address token,
        uint256 depositFee,
        uint256 withdrawalFee,
        uint256 maxDeposit
    ) external onlyOwner {
        require(tokenInfo[token].isSupported, 'Token not supported');
        require(depositFee <= FEE_DENOMINATOR, 'Invalid deposit fee');
        require(withdrawalFee <= FEE_DENOMINATOR, 'Invalid withdrawal fee');

        tokenInfo[token].depositFee = depositFee;
        tokenInfo[token].withdrawalFee = withdrawalFee;
        tokenInfo[token].maxDeposit = maxDeposit;
        emit TokenUpdated(token, depositFee, withdrawalFee, maxDeposit);
    }

    /// @inheritdoc IVaultToken
    function setFeeRecipient(address _feeRecipient) external onlyOwner {
        require(_feeRecipient != address(0), 'Invalid fee recipient');
        address oldRecipient = feeRecipient;
        feeRecipient = _feeRecipient;
        emit FeeRecipientChanged(oldRecipient, _feeRecipient);
    }

    /// @inheritdoc IVaultToken
    function setMaxDeposit(
        address token,
        uint256 maxDeposit
    ) external onlyOwner {
        require(tokenInfo[token].isSupported, 'Token not supported');
        tokenInfo[token].maxDeposit = maxDeposit;
        emit TokenUpdated(
            token,
            tokenInfo[token].depositFee,
            tokenInfo[token].withdrawalFee,
            maxDeposit
        );
    }

    /// @inheritdoc IVaultToken
    function deposit(address token, uint256 amount) external {
        _validateAndTransferDeposit(token, amount);
        
        TokenInfo storage info = tokenInfo[token];
        // Adjust for token decimals
        uint256 netAmount = translateIncomingDecimals(info.decimals, amount);

        // Apply deposit fee
        if (info.depositFee != 0) {
            uint256 fee = (netAmount * info.depositFee) / FEE_DENOMINATOR;
            _mint(feeRecipient, fee);
            netAmount -= fee;
        }

        // Mint wrapped token to the user
        _mint(msg.sender, netAmount);
    }

    /// @inheritdoc IVaultToken
    function depositAndBurn(address token, uint256 amount) external {
        _validateAndTransferDeposit(token, amount);
        emit TokensAdded(token, amount);
    }

    /**
     * @notice Internal function to validate and transfer deposit
     * @param token Address of the token to deposit
     * @param amount Amount of tokens to deposit
     */
    function _validateAndTransferDeposit(address token, uint256 amount) private {
        TokenInfo storage info = tokenInfo[token];
        require(info.isSupported, 'Unsupported token');
        require(amount > 0, 'Amount must be greater than zero');

        // Check if the total deposits would exceed maxDeposit
        uint256 currentBalance = IERC20(token).balanceOf(address(this));
        require(
            currentBalance + amount <= info.maxDeposit,
            'Deposit exceeds maximum allowable total deposits'
        );

        // Transfer the token to the contract
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
    }

    /// @inheritdoc IVaultToken
    function withdraw(address token, uint256 amount) external {
        TokenInfo storage info = tokenInfo[token];
        require(info.isSupported, 'Unsupported token');
        require(amount > 0, 'Amount must be greater than zero');

        // Burn wrapped token from the user
        _burn(msg.sender, amount);

        // Apply withdrawal fee
        uint256 netAmount = amount;
        if (info.withdrawalFee != 0) {
            uint256 fee = (amount * info.withdrawalFee) / FEE_DENOMINATOR;
            _mint(feeRecipient, fee);
            netAmount -= fee;
        }

        // Adjust for token decimals
        uint256 grossAmount = translateOutGoingDecimals(
            info.decimals,
            netAmount
        );

        // Transfer the token back to the user
        IERC20(token).safeTransfer(msg.sender, grossAmount);
    }

    /**
     * @notice Translates incoming token amounts to vault token decimals
     * @param decimals Number of decimals of the incoming token
     * @param amount Amount to translate
     * @return Translated amount in vault token decimals
     */
    function translateIncomingDecimals(
        uint8 decimals,
        uint256 amount
    ) internal pure returns (uint256) {
        if (decimals <= 18) {
            return amount * (10 ** (18 - decimals));
        } else {
            return amount / (10 ** (decimals - 18));
        }
    }

    /**
     * @notice Translates vault token amounts to outgoing token decimals
     * @param decimals Number of decimals of the outgoing token
     * @param amount Amount to translate
     * @return Translated amount in outgoing token decimals
     */
    function translateOutGoingDecimals(
        uint8 decimals,
        uint256 amount
    ) internal pure returns (uint256) {
        if (decimals <= 18) {
            return amount / (10 ** (18 - decimals));
        } else {
            return amount * (10 ** (decimals - 18));
        }
    }

    /// @inheritdoc IVaultToken
    function getVaultReserves()
        external
        view
        returns (address[] memory, uint256[] memory)
    {
        uint256[] memory balances = new uint256[](supportedTokens.length);
        for (uint256 i = 0; i < supportedTokens.length; i++) {
            balances[i] = IERC20(supportedTokens[i]).balanceOf(address(this));
        }
        return (supportedTokens, balances);
    }

    /// @inheritdoc IVaultToken
    function getAllTokenInfo()
        external
        view
        returns (address[] memory, TokenInfo[] memory, uint256[] memory)
    {
        uint256 length = supportedTokens.length;
        TokenInfo[] memory infos = new TokenInfo[](length);
        uint256[] memory reserves = new uint256[](length);

        for (uint256 i = 0; i < length; i++) {
            address token = supportedTokens[i];
            infos[i] = tokenInfo[token];
            reserves[i] = IERC20(token).balanceOf(address(this));
        }

        return (supportedTokens, infos, reserves);
    }
}
