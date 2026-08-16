// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;
import {RLPEncode} from '../utils/RLPEncode.sol';
import {RLPReader} from '../utils/RLPReader.sol';

struct Transfer {
    bytes token; // Identifier for the asset being transferred.
    bytes from; // Sender address on the originating network.
    bytes to; // Recipient address on the destination network.
    uint256 amount; // Amount of the asset to transfer.
    bytes data; // Encoded data to facilitate additional logic.
}

library TransferLib {
    using RLPEncode for bytes;
    using RLPEncode for bytes[];
    using RLPEncode for uint256;

    using RLPReader for bytes;
    using RLPReader for uint;
    using RLPReader for RLPReader.RLPItem;

    /// @notice Encodes a Transfer struct into RLP format.
    /// @param transfer The Transfer struct to encode.
    /// @return The RLP-encoded bytes.
    function encode(
        Transfer memory transfer
    ) internal pure returns (bytes memory) {
        bytes[] memory data = new bytes[](5);
        data[0] = transfer.token.encodeBytes();
        data[1] = transfer.from.encodeBytes();
        data[2] = transfer.to.encodeBytes();
        data[3] = transfer.amount.encodeUint();
        data[4] = transfer.data.encodeBytes();

        return data.encodeList();
    }

    /// @notice Decodes RLP-encoded bytes into a Transfer struct.
    /// @param encoded The RLP-encoded bytes.
    /// @return The decoded Transfer struct.
    function decode(
        bytes memory encoded
    ) internal pure returns (Transfer memory) {
        RLPReader.RLPItem[] memory data = encoded.toRlpItem().toList();

        return Transfer(
            data[0].toBytes(),
            data[1].toBytes(),
            data[2].toBytes(),
            data[3].toUint(),
            data[4].toBytes()
        );
    }
}
