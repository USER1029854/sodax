// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;
pragma abicoder v2;

import "openzeppelin-contracts-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "openzeppelin-contracts-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "../../library/interfaces/IConnectionV3.sol";
import "./Utils.sol";

uint256 constant MAX_VALIDATORS = 100;
uint256 constant HUB_CHAIN_ID = 146;

contract ConnectionV3 is IConnectionV3, UUPSUpgradeable, OwnableUpgradeable {
    mapping(uint256 => mapping(uint256 => bool)) receipts;

    uint256 public connSn;
    uint256 public chainId;
    address[] private validators;
    uint8 private validatorsThreshold;

    // Hub-specific: Per-chain validator configuration
    struct ValidatorConfig {
        address[] validators;
        uint8 threshold;
    }
    mapping(uint256 => ValidatorConfig) private perChainValidatorConfig;

    event Message(
        uint256 srcChainId,
        bytes srcAddress,
        uint256 connSn,
        uint256 dstChainId,
        bytes dstAddress,
        bytes payload
    );

    event ValidatorSetAdded(address[] _validators, uint8 _threshold);
    event PerChainValidatorSetAdded(uint256 indexed srcChainId, address[] _validators, uint8 _threshold);

    /* ========== MODIFIERS ========== */

    modifier onlyHub() {
        _checkHub();
        _;
    }

    /* ========== UUPS ========== */
    //solhint-disable-next-line no-empty-blocks
    function _authorizeUpgrade(address) internal override onlyOwner {}

    function getImplementation() external view returns (address) {
        return ERC1967Utils.getImplementation();
    }

    function initialize(uint256 _chainId) public initializer {
        chainId = _chainId;
        __Ownable_init(msg.sender);
    }

    /* ========== CORE FUNCTIONS (ALL CHAINS) ========== */

    function listValidators() external view returns (address[] memory) {
        return validators;
    }

    function updateValidators(
        bytes[] memory _validators,
        uint8 _threshold
    ) external onlyOwner {
        require(_threshold > 0, "Invalid threshold");
        require(validators.length < MAX_VALIDATORS, "Invalid Amount of validators");

        delete validators;
        for (uint i = 0; i < _validators.length; i++) {
            address validators_address = Utils.publicKeyToAddress(
                _validators[i]
            );
            if (
                !_isInArray(validators, validators_address) &&
                validators_address != address(0)
            ) {
                validators.push(validators_address);
            }
        }

        require(validators.length >= _threshold, "Not enough validators");
        validatorsThreshold = _threshold;
        emit ValidatorSetAdded(validators, _threshold);
    }

    function isValidator(address signer) public view returns (bool isVal) {
        return _isInArray(validators, signer);
    }

    function sendMessage(
        uint256 dstChainId,
        bytes memory dstAddress,
        bytes memory payload
    ) external override payable {
        connSn++;
        emit Message(
            chainId,
            abi.encodePacked(msg.sender),
            connSn,
            dstChainId,
            dstAddress,
            payload
        );
    }

    /**
     *
     * @param srcChainId Source Network Chain Id
     * @param srcAddress Source contract(dapp) address
     * @param _connSn Connection Sn
     * @param _payload Message Bytes
     * @param signatures Message signatures
     */
    function verifyMessage(
        uint256 srcChainId,
        bytes calldata srcAddress,
        uint256 _connSn,
        bytes memory _payload,
        bytes[] calldata signatures
    ) public override {
        require(!receipts[srcChainId][_connSn], "Message already processed");
        receipts[srcChainId][_connSn] = true;

        // Determine which validator set and threshold to use
        (address[] memory validatorSet, uint8 threshold) = _getValidatorConfig(srcChainId);
        
        require(signatures.length >= threshold, "Not enough signatures passed");

        bytes32 messageHash = Utils.getMessageHash(
            srcChainId,
            srcAddress,
            _connSn,
            _payload,
            chainId,
            abi.encodePacked(msg.sender)
        );
        uint signerCount = 0;
        address[] memory collectedSigners = new address[](signatures.length);

        for (uint i = 0; i < signatures.length; i++) {
            address signer = Utils.recoverSigner(messageHash, signatures[i]);
            require(signer != address(0), "Invalid signature");
            
            if (
                !_isInArray(collectedSigners, signer) &&
                _isInArray(validatorSet, signer)
            ) {
                collectedSigners[signerCount] = signer;
                signerCount++;
                if (signerCount >= threshold) {
                    return;
                }
            }
        }
        require(
            signerCount >= threshold,
            "Not enough valid signatures passed"
        );
    }

    function withdrawFee() external onlyOwner {
        payable(owner()).transfer(address(this).balance);
    }

    /**
     @notice Gets a message receipt
     @param srcChainId String ( Network Id )
     @param _connSn Integer ( connection message sn )
     @return boolean if is has been recived or not
     */
    function getReceipt(
        uint256 srcChainId,
        uint256 _connSn
    ) public view returns (bool) {
        return receipts[srcChainId][_connSn];
    }

    /**
        @notice Set the required signature count for verification.
        @param _count The desired count.
     */
    function setValidatorThreshold(uint8 _count) external onlyOwner {
        require(_count > 0, "Invalid threshold");
        require(validators.length >= _count, "Not enough validators");
        validatorsThreshold = _count;
    }

    function getValidatorThreshold() external view returns (uint8) {
        return validatorsThreshold;
    }

    /* ========== HUB-SPECIFIC FUNCTIONS (CHAIN ID 146 ONLY) ========== */

    /**
     * @notice List validators for a specific source chain (hub only)
     * @param srcChainId The source chain ID
     * @return Array of validator addresses for the given chain
     */
    function listPerChainValidators(uint256 srcChainId) external view onlyHub returns (address[] memory) {
        return perChainValidatorConfig[srcChainId].validators;
    }

    /**
     * @notice Get threshold for a specific source chain (hub only)
     * @param srcChainId The source chain ID
     * @return Threshold value for the given chain
     */
    function getPerChainThreshold(uint256 srcChainId) external view onlyHub returns (uint8) {
        return perChainValidatorConfig[srcChainId].threshold;
    }

    /**
     * @notice Get complete validator configuration for a specific source chain (hub only)
     * @param srcChainId The source chain ID
     * @return validators Array of validator addresses
     * @return threshold Minimum signatures required
     */
    function getPerChainValidatorConfig(uint256 srcChainId) 
        external 
        view 
        onlyHub 
        returns (address[] memory validators, uint8 threshold) 
    {
        ValidatorConfig storage config = perChainValidatorConfig[srcChainId];
        return (config.validators, config.threshold);
    }

    /**
     * @notice Update validators for a specific source chain (hub only)
     * @param srcChainId The source chain ID
     * @param _validators Array of validator public keys
     * @param _threshold Minimum signatures required
     */
    function updatePerChainValidators(
        uint256 srcChainId,
        bytes[] memory _validators,
        uint8 _threshold
    ) external onlyOwner onlyHub {
        require(_threshold > 0, "Invalid threshold");
        require(_validators.length <= MAX_VALIDATORS, "Invalid Amount of validators");

        delete perChainValidatorConfig[srcChainId].validators;
        
        for (uint i = 0; i < _validators.length; i++) {
            address validators_address = Utils.publicKeyToAddress(_validators[i]);
            if (
                !_isInArray(perChainValidatorConfig[srcChainId].validators, validators_address) &&
                validators_address != address(0)
            ) {
                perChainValidatorConfig[srcChainId].validators.push(validators_address);
            }
        }

        require(perChainValidatorConfig[srcChainId].validators.length >= _threshold, "Not enough validators");
        perChainValidatorConfig[srcChainId].threshold = _threshold;
        
        emit PerChainValidatorSetAdded(srcChainId, perChainValidatorConfig[srcChainId].validators, _threshold);
    }

    /**
     * @notice Remove per-chain validator configuration (hub only)
     * @param srcChainId The source chain ID to remove
     */
    function removePerChainValidators(uint256 srcChainId) external onlyOwner onlyHub {
        delete perChainValidatorConfig[srcChainId];
        
        emit PerChainValidatorSetAdded(srcChainId, new address[](0), 0);
    }

    /* ========== INTERNAL FUNCTIONS ========== */

    /**
     * @notice Get the appropriate validator configuration for verification
     * @param srcChainId Source chain ID
     * @return validatorSet Array of validator addresses to use
     * @return threshold Minimum signatures required
     */
    function _getValidatorConfig(uint256 srcChainId) 
        internal 
        view 
        returns (address[] memory validatorSet, uint8 threshold) 
    {
        // Hub chain: check if per-chain validators exist
        if (chainId == HUB_CHAIN_ID && perChainValidatorConfig[srcChainId].validators.length > 0) {
            ValidatorConfig storage config = perChainValidatorConfig[srcChainId];
            return (config.validators, config.threshold);
        }
        
        // Default: use global validators
        return (validators, validatorsThreshold);
    }

    /**
     * @notice Check if an address exists in an array
     * @param array The array to search
     * @param element The address to find
     * @return True if element exists in array
     */
    function _isInArray(address[] memory array, address element) 
        internal 
        pure 
        returns (bool) 
    {
        for (uint i = 0; i < array.length; i++) {
            if (array[i] == element) return true;
        }
        return false;
    }

    function _checkHub() internal view {
        require(chainId == HUB_CHAIN_ID, "Only hub supports per-chain validators");
    }
}