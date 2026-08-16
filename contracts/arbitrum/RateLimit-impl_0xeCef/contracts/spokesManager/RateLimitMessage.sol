// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import {RLPReader} from "../utils/RLPReader.sol";
import {RLPEncode} from '../utils/RLPEncode.sol';
import 'forge-std/Test.sol';

library Messages {
    using RLPReader for bytes;
    using RLPReader for uint;
    using RLPReader for RLPReader.RLPItem;

    using RLPEncode for bytes;
    using RLPEncode for bytes[];
    using RLPEncode for uint256;

    enum TransferType { None, HubAdmin, HubSigners, RateLimit, ResetRateLimit, Pause }

    struct Payload {
        bytes data;
        bytes signature;
    }

    struct Message {
        TransferType kind;
        uint256 deadline;
        bytes data;
    }

    struct SetHubAdmin {
        bytes hubAdmin;
    }

    struct SetHubSigners {
        bytes[] signers;  // raw bytes, expected to be 20 bytes representing evm address
    }

    struct SetRateLimit {
        bytes token;
        uint256 ratePerSecond;
        uint256 maxAvailableWithdraw;
        uint256 dstChainId;
    }

    struct ResetRateLimit {
        bytes token;
        uint256 dstChainId;
    }

    function encodePayload(Payload memory payload) internal pure returns (bytes memory encoded) {
        bytes[] memory data = new bytes[](2);
        data[0] = payload.data.encodeBytes();
        data[1] = payload.signature.encodeBytes();
        return data.encodeList();
    }

    function encodeMessage(Message memory message) internal pure returns (bytes memory encoded) {
        bytes[] memory data = new bytes[](3);
        data[0] = uint256(message.kind).encodeUint();
        data[1] = message.deadline.encodeUint();
        data[2] = message.data.encodeBytes();
        return data.encodeList();
    }

    function encodeHubAdmin(SetHubAdmin memory hubAdmin) internal pure returns (bytes memory encoded) {
        bytes[] memory data = new bytes[](1);
        data[0] = hubAdmin.hubAdmin.encodeBytes();
        return data.encodeList();
    }

    function encodeHubSigners(SetHubSigners memory hubSigners) internal pure returns (bytes memory encoded) {
        bytes[] memory data = new bytes[](1);
        bytes[] memory signers = new bytes[](hubSigners.signers.length);
        for (uint256 i = 0; i < hubSigners.signers.length; i++) {
            signers[i] = hubSigners.signers[i].encodeBytes();
        }
        data[0] = signers.encodeList().encodeBytes();
        return data.encodeList();
    }

    function encodeResetRateLimit(ResetRateLimit memory reset) internal pure returns (bytes memory) {
        bytes[] memory data = new bytes[](2);
        data[0] = reset.token.encodeBytes();
        data[1] = reset.dstChainId.encodeUint();
        return data.encodeList();
    }

    function encodeRateLimit(SetRateLimit memory rateLimit) internal pure returns (bytes memory encoded) {
        bytes[] memory data = new bytes[](4);
        data[0] = (rateLimit.token).encodeBytes();
        data[1] = rateLimit.ratePerSecond.encodeUint();
        data[2] = rateLimit.maxAvailableWithdraw.encodeUint();
        data[3] = rateLimit.dstChainId.encodeUint();
        return data.encodeList();
    }

    function decodePayload(bytes memory encoded) internal pure returns (Payload memory payload) {
        RLPReader.RLPItem[] memory items = encoded.toRlpItem().toList();
        payload.data = items[0].toBytes();
        payload.signature = items[1].toBytes();
    }

    function decodeMessage(bytes memory encoded) internal pure returns (TransferType kind, uint256 deadline, bytes memory data) {
        RLPReader.RLPItem[] memory items = encoded.toRlpItem().toList();
        kind = TransferType(items[0].toUint());
        deadline = items[1].toUint();
        data = items[2].toBytes();
    }

    /// @notice Decode SetHubSigner message from RLP encoded bytes
    function decodeHubSigners(bytes memory encoded) internal pure returns (bytes[] memory hubSigners) {
        RLPReader.RLPItem[] memory items = encoded.toRlpItem().toList();
        RLPReader.RLPItem[] memory signers = items[0].toBytes().toRlpItem().toList();
        hubSigners = new bytes[](signers.length);
        for (uint256 i = 0; i < signers.length; i++) {
            hubSigners[i] = signers[i].toBytes();
        }
    }

    /// @notice Decode SetRateLimit message from RLP encoded bytes
    function decodeRateLimit(bytes memory encoded) internal pure returns (SetRateLimit memory rateLimit) {
        RLPReader.RLPItem[] memory items = encoded.toRlpItem().toList();

        rateLimit.token = items[0].toBytes();
        rateLimit.ratePerSecond = items[1].toUint();
        rateLimit.maxAvailableWithdraw = items[2].toUint();
        rateLimit.dstChainId = items[3].toUint();
    }

    /// @notice Decode ResetRateLimit message from RLP encoded bytes
    function decodeResetRateLimit(bytes memory encoded) internal pure returns (ResetRateLimit memory reset) {
        RLPReader.RLPItem[] memory items = encoded.toRlpItem().toList();
        reset.token = items[0].toBytes();
        reset.dstChainId = items[1].toUint();
    }

    // @notice Decode HubAdmin message from RLP encoded bytes
    function decodeHubAdmin(bytes memory encoded) internal pure returns (address hubAdmin) {
        RLPReader.RLPItem[] memory items = encoded.toRlpItem().toList();
        hubAdmin = items[0].toAddress();
        
    }
}
