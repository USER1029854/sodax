// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;
pragma abicoder v2;

import "openzeppelin-contracts-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "openzeppelin-contracts-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "../../library/interfaces/IConnectionV3.sol";
import "./Utils.sol";

uint256 constant MAX_VALIDATORS = 100;

contract ConnectionV3 is IConnectionV3, UUPSUpgradeable, OwnableUpgradeable {
    mapping(uint256 => mapping(uint256 => bool)) receipts;

    uint256 public connSn;
    uint256 public chainId;
    address[] private validators;
    uint8 private validatorsThreshold;

    event Message(
        uint256 srcChainId,
        bytes srcAddress,
        uint256 connSn,
        uint256 dstChainId,
        bytes dstAddress,
        bytes payload
    );

    event ValidatorSetAdded(address[] _validators, uint8 _threshold);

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
                !isValidator(validators_address) &&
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
        for (uint i = 0; i < validators.length; i++) {
            if (validators[i] == signer) {
                return true;
            }
        }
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
        require(
            signatures.length >= validatorsThreshold,
            "Not enough signatures passed"
        );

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
                !isValidatorProcessed(collectedSigners, signer) &&
                existsInValidators(signer)
            ) {
                collectedSigners[signerCount] = signer;
                signerCount++;
                if (signerCount >= validatorsThreshold) {
                    return;
                }
            }
        }
        require(
            signerCount >= validatorsThreshold,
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

    function existsInValidators(address signer) internal view returns (bool) {
        for (uint i = 0; i < validators.length; i++) {
            if (validators[i] == signer) return true;
        }
        return false;
    }

    function isValidatorProcessed(
        address[] memory processedSigners,
        address signer
    ) internal pure returns (bool) {
        for (uint i = 0; i < processedSigners.length; i++) {
            if (processedSigners[i] == signer) {
                return true;
            }
        }
        return false;
    }
}
