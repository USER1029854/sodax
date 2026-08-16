// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import '@openzeppelin/proxy/beacon/IBeacon.sol';

contract MinimalWalletProxy {
    address public immutable beacon;

    constructor(address _beacon) {
        beacon = _beacon;
    }

    fallback() external payable {
        // Fetch implementation address from the beacon
        address implementation = IBeacon(beacon).implementation();

        assembly {
            // Copy calldata to memory
            calldatacopy(0, 0, calldatasize())

            // Perform delegatecall to the implementation
            let result := delegatecall(gas(), implementation, 0, calldatasize(), 0, 0)

            // Copy returndata to memory
            returndatacopy(0, 0, returndatasize())

            // Check result and revert if delegatecall failed
            switch result
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }

    // Optional: Receive function to handle plain Ether transfers
    receive() external payable {}
}
