// SPDX-License-Identifier: MIT
pragma solidity >=0.8.0 ;

library AddressLib {
   function toAddress(bytes memory addrBytes) internal pure returns (address) {
        require(addrBytes.length == 20, "Invalid data length");
        
        address decodedAddress;

        // Inline assembly for efficient decoding
        assembly {
            decodedAddress := mload(add(addrBytes, 20))
        }

        return decodedAddress;
    }

      function toBytes(address _address) internal pure returns (bytes memory) {
        return abi.encodePacked(_address);
    }
}
