// SPDX-License-Identifier: Apache-2.0
pragma solidity >=0.8.0;

import {console2} from "forge-std/Test.sol";

library Utils {

    function recoverSigner(
        bytes32 messageHash,
        bytes memory signature
    ) internal pure returns (address) {
        require(signature.length == 65, "Invalid signature length");
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := mload(add(signature, 32))
            s := mload(add(signature, 64))
            v := byte(0, mload(add(signature, 96)))
        }
        if (v < 27) {
            v += 27;
        }
        require(v == 27 || v == 28, "Invalid signature 'v' value");
        return ecrecover(messageHash, v, r, s);
    }
    function getMessageHash(
        uint256 srcChainId,
        bytes memory srcAddress,
        uint256 _connSn,
        bytes memory _msg,
        uint256 dstChainId,
        bytes memory dappAddr

    ) internal pure returns (bytes32) {
        bytes memory encoded = abi
            .encodePacked(
                trimmedBeBytes(srcChainId),
                srcAddress,
                trimmedBeBytes(_connSn),
                _msg,
                trimmedBeBytes(dstChainId),
                dappAddr
            );
        return keccak256(encoded);
    }

    function publicKeyToAddress(
        bytes memory publicKey
    ) internal pure returns (address addr) {
        require(publicKey.length == 65, "Invalid public key length");

        bytes32 hash;

        assembly {
            let publicKeyStart := add(publicKey, 0x20)
            let destinationStart := add(publicKeyStart, 1)
            hash := keccak256(destinationStart, 64)
        }

        addr = address(uint160(uint256(hash)));
    }

    function trimmedBeBytes(uint256 number) public pure returns (bytes memory) {
        bytes memory temp = abi.encodePacked(number);
        uint256 startIndex = 0;
        while (startIndex < temp.length && temp[startIndex] == 0) {
            startIndex++;
        }
        bytes memory result = new bytes(temp.length - startIndex);
        for (uint256 i = 0; i < result.length; i++) {
            result[i] = temp[startIndex + i];
        }
        return result;
    }
}
