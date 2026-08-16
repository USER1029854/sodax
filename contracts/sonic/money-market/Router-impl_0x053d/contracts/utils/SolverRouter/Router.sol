// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import './RouterOperations.sol';
import '@openzeppelin-upgradeable/proxy/utils/Initializable.sol';
import '@openzeppelin-upgradeable/access/OwnableUpgradeable.sol';
import '@openzeppelin-upgradeable/proxy/utils/UUPSUpgradeable.sol';

/**
 * @title Router
 * @notice A utility contract for executing arbitrary contract calls with result substitution
 */
contract Router is RouterOperations, Initializable, OwnableUpgradeable, UUPSUpgradeable {
    /// @notice Addresses that are allowed to use the router in addition to the owner
    mapping(address => bool) private _authorizedCallers;

    event AuthorizedCallerAdded(address indexed account);
    event AuthorizedCallerRemoved(address indexed account);

    struct Call {
        address target;
        bytes[] args;
        bytes6 storeAs;
        bytes value;
    }

    /// @dev Reserved storage slots from the previous (persistent-storage) implementation.
    /// Must be retained for UUPS upgrade compatibility. Memory now lives in transient storage.
    mapping(bytes6 => bytes) private __deprecated_memoryStore;
    bytes6[] private __deprecated_storedKeys;

    /// @dev Namespace for derived transient storage slots used by the per-execution memory store.
    bytes32 private constant _TRANSIENT_NS = keccak256('sodax.solverRouter.transientMemoryStore.v1');

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize() public initializer {
        __Ownable_init(msg.sender);
        __UUPSUpgradeable_init();
    }

    modifier onlyAuthorized() {
        require(msg.sender == owner() || _authorizedCallers[msg.sender], 'Not authorized');
        _;
    }

    /// @notice Add an address that is allowed to call `execute`
    /// @param account The address to authorize
    function addAuthorizedCaller(address account) external onlyOwner {
        require(account != address(0), 'Invalid address');
        require(!_authorizedCallers[account], 'Already authorized');
        _authorizedCallers[account] = true;
        emit AuthorizedCallerAdded(account);
    }

    /// @notice Remove an address from the authorized list
    /// @param account The address to de-authorize
    function removeAuthorizedCaller(address account) external onlyOwner {
        require(_authorizedCallers[account], 'Not authorized');
        delete _authorizedCallers[account];
        emit AuthorizedCallerRemoved(account);
    }

    /// @notice Check if an address is authorized (excluding the owner)
    function isAuthorizedCaller(address account) external view returns (bool) {
        return _authorizedCallers[account];
    }

    /// @dev UUPS requires this function to restrict upgrades to authorized accounts.
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    function getImplementation() external view returns (address) {
        return ERC1967Utils.getImplementation();
    }

    function execute(Call[] calldata calls) external payable onlyAuthorized {
        uint callsLength = calls.length;
        for (uint i = 0; i < callsLength; i++ ) {
            Call calldata currentCall = calls[i];

            bytes memory data = _resolveCallData(currentCall.args);

            // Resolve value from storage if it's a 6-byte key
            bytes memory callValueBytes = currentCall.value;
            if (callValueBytes.length == 6) {
                bytes6 key = bytes6(callValueBytes);
                bytes memory storedValue = _tloadBytes(key);
                if (storedValue.length > 0) {
                    // Decode the stored value as uint256
                    callValueBytes = storedValue;
                }
            }

            uint256 callValue = uint256(bytes32(callValueBytes));

            // Make the call
            (bool success, bytes memory result) = currentCall.target.call{value: callValue}(data);
            require(success, 'Call failed');

            // Store result if needed
            if (currentCall.storeAs != bytes6(0)) {
                _tstoreBytes(currentCall.storeAs, result);
            }
        }
        // Transient storage is automatically cleared at the end of the transaction.
    }

    /// @dev Build the encoded call payload from `args` in a single pass.
    ///
    /// `args[0]` is treated as the literal head (selector + leading bytes); for
    /// every subsequent element, a 6-byte slot is treated as a transient-memory
    /// key and replaced by the stored value when one exists, otherwise the raw
    /// 6 bytes are appended unchanged. We grow the output buffer in-place at
    /// the free memory pointer — no intermediate `bytes[] memory` array, no
    /// pre-pass to compute total length — avoiding the O(N^2) memory churn of
    /// chained `bytes.concat` while keeping fixed overhead small for low N.
    function _resolveCallData(bytes[] calldata args) private view returns (bytes memory data) {
        uint argsLength = args.length;
        if (argsLength == 0) return data;

        bytes32 ns = _TRANSIENT_NS;

        assembly {
            data := mload(0x40)
            // dst = first writable byte of `data` (after the length slot).
            let dst := add(data, 0x20)
            let argsOff := args.offset

            for { let j := 0 } lt(j, argsLength) { j := add(j, 1) } {
                // `args[j]` calldata layout: offset stored at argsOff + j*32,
                // relative to argsOff. Resolves to the bytes-element header
                // (length word, then payload).
                let elemHead := add(argsOff, calldataload(add(argsOff, mul(j, 0x20))))
                let argLen := calldataload(elemHead)
                let argDataOff := add(elemHead, 0x20)

                let copied := 0
                if and(gt(j, 0), eq(argLen, 6)) {
                    // 6-byte arg: candidate for transient-memory substitution.
                    // calldata pads bytes-elements with zero bytes after the
                    // payload up to the 32-byte boundary, so reading 32 bytes
                    // here yields exactly `abi.encode(bytes6 key)`.
                    mstore(0x00, calldataload(argDataOff))
                    mstore(0x20, ns)
                    let headSlot := keccak256(0x00, 0x40)
                    let storedLen := tload(headSlot)
                    if storedLen {
                        mstore(0x00, headSlot)
                        let dataRoot := keccak256(0x00, 0x20)
                        let chunks := shr(5, add(storedLen, 31))
                        for { let i := 0 } lt(i, chunks) { i := add(i, 1) } {
                            mstore(add(dst, mul(i, 0x20)), tload(add(dataRoot, i)))
                        }
                        dst := add(dst, storedLen)
                        copied := 1
                    }
                }

                if iszero(copied) {
                    calldatacopy(dst, argDataOff, argLen)
                    dst := add(dst, argLen)
                }
            }

            // Finalize: write length, advance free-memory pointer to next
            // 32-aligned slot past our buffer.
            let total := sub(dst, add(data, 0x20))
            mstore(data, total)
            mstore(0x40, and(add(dst, 0x1f), not(0x1f)))
        }
    }

    /// @dev Compute the head transient slot for a memory key.
    /// The length of the stored bytes lives at this slot; the data lives at slots
    /// derived from `keccak256(abi.encode(headSlot))` onward, mirroring Solidity's
    /// in-storage layout for `bytes` values inside a mapping.
    function _memHeadSlot(bytes6 key) private pure returns (bytes32) {
        return keccak256(abi.encode(key, _TRANSIENT_NS));
    }

    function _tstoreBytes(bytes6 key, bytes memory value) private {
        bytes32 headSlot = _memHeadSlot(key);
        uint256 len = value.length;
        assembly {
            tstore(headSlot, len)
        }
        if (len == 0) return;
        bytes32 dataRoot = keccak256(abi.encode(headSlot));
        uint256 chunks = (len + 31) / 32;
        for (uint256 i = 0; i < chunks; i++) {
            bytes32 slot = bytes32(uint256(dataRoot) + i);
            assembly {
                let word := mload(add(value, add(0x20, mul(i, 0x20))))
                tstore(slot, word)
            }
        }
    }

    /// @notice Compressed-calldata entry point. Equivalent functionality to `execute(Call[])`
    /// but takes a single packed `bytes` payload, saving substantial L2 calldata cost.
    ///
    /// Format (all multi-byte ints big-endian):
    ///
    ///   uint8  numCalls
    ///   for each call:
    ///     address target           (20)
    ///     uint8   valueTag         (0=none, 1=inline u256, 2=key reference)
    ///       if 1: uint256 value    (32)
    ///       if 2: uint8   valueKey (1)
    ///     uint8   storeAs          (1; 0 = don't store, 1..255 = transient slot index)
    ///     uint16  payloadLen       (2)
    ///     bytes   payload          (payloadLen)
    ///     uint8   subsCount        (1)
    ///     for each sub (subs MUST be sorted by ascending offset):
    ///       uint16 offset          (2; position in payload to splice)
    ///       uint16 oldLen          (2; bytes to remove at that offset)
    ///       uint8  keyIndex        (1; transient slot to load value from)
    ///
    /// Substitution loads `bytes memory v = _tload(keyIndex)` and replaces
    /// `payload[offset .. offset+oldLen)` with `v`. Variable-length is supported:
    /// when `v.length != oldLen`, all bytes that follow shift accordingly. The
    /// encoder is responsible for emitting `payload` such that any internal
    /// ABI offsets are correct for the post-splice layout.
    ///
    /// Inner reverts are bubbled verbatim (unlike `execute`, which wraps as 'Call failed').
    function executeC(bytes calldata data) external payable onlyAuthorized {
        bytes32 ns = _TRANSIENT_NS;

        assembly {
            // ----- helpers (each gets its own stack frame) ------------------

            function headSlot(nsArg, keyByte) -> h {
                mstore(0x00, shl(208, keyByte))
                mstore(0x20, nsArg)
                h := keccak256(0x00, 0x40)
            }

            // Splice the value stored under `keyByte` into memory at `dst`.
            // Returns the number of bytes written. Reverts if the key is unset.
            function spliceLoad(nsArg, keyByte, dst) -> written {
                let h := headSlot(nsArg, keyByte)
                written := tload(h)
                if iszero(written) {
                    // MissingSubValue(uint8)
                    mstore(0x00, 0x4d3a8e9e00000000000000000000000000000000000000000000000000000000)
                    mstore(0x04, keyByte)
                    revert(0x00, 0x24)
                }
                mstore(0x00, h)
                let root := keccak256(0x00, 0x20)
                let chunks := shr(5, add(written, 31))
                for { let k := 0 } lt(k, chunks) { k := add(k, 1) } {
                    mstore(add(dst, shl(5, k)), tload(add(root, k)))
                }
            }

            // Persist `len` bytes from memory at `src` under `keyByte`.
            function tstoreFromMem(nsArg, keyByte, src, len) {
                let h := headSlot(nsArg, keyByte)
                tstore(h, len)
                if len {
                    mstore(0x00, h)
                    let root := keccak256(0x00, 0x20)
                    let chunks := shr(5, add(len, 31))
                    for { let k := 0 } lt(k, chunks) { k := add(k, 1) } {
                        tstore(add(root, k), mload(add(src, shl(5, k))))
                    }
                }
            }

            // Build spliced call payload at `buf`. Returns end-of-buffer pointer.
            function splice(payloadOff, payloadLen, subPtr, subsCount, nsArg, buf) -> dst {
                dst := buf
                let payloadCur := payloadOff
                let payloadEnd := add(payloadOff, payloadLen)
                for { let s := 0 } lt(s, subsCount) { s := add(s, 1) } {
                    let subWord := calldataload(subPtr)
                    let subOff := shr(240, subWord)
                    let oldLen := and(shr(224, subWord), 0xffff)
                    let subKey := and(shr(216, subWord), 0xff)
                    subPtr := add(subPtr, 5)

                    let preLen := sub(add(payloadOff, subOff), payloadCur)
                    calldatacopy(dst, payloadCur, preLen)
                    dst := add(dst, preLen)
                    payloadCur := add(payloadCur, add(preLen, oldLen))

                    dst := add(dst, spliceLoad(nsArg, subKey, dst))
                }
                let tailLen := sub(payloadEnd, payloadCur)
                calldatacopy(dst, payloadCur, tailLen)
                dst := add(dst, tailLen)
            }

            // Resolve a value field: tag 0 -> 0, tag 1 -> inline u256, tag 2 -> first word
            // of the stored value at the referenced key. Returns (callValue, newCursor).
            function readValue(nsArg, cur) -> v, newCur {
                let tag := shr(248, calldataload(cur))
                newCur := add(cur, 1)
                switch tag
                case 1 {
                    v := calldataload(newCur)
                    newCur := add(newCur, 32)
                }
                case 2 {
                    let k := shr(248, calldataload(newCur))
                    newCur := add(newCur, 1)
                    let h := headSlot(nsArg, k)
                    if tload(h) {
                        mstore(0x00, h)
                        v := tload(keccak256(0x00, 0x20))
                    }
                }
            }

            // Process one call. Returns the cursor advanced past this call's record.
            function runOne(nsArg, cur) -> newCur {
                let target := shr(96, calldataload(cur))
                cur := add(cur, 20)

                let callValue := 0
                callValue, cur := readValue(nsArg, cur)

                let storeAsKey := shr(248, calldataload(cur))
                cur := add(cur, 1)

                let payloadLen := shr(240, calldataload(cur))
                cur := add(cur, 2)
                let payloadOff := cur
                cur := add(cur, payloadLen)

                let subsCount := shr(248, calldataload(cur))
                cur := add(cur, 1)
                let subPtr := cur
                cur := add(cur, mul(subsCount, 5))

                let buf := mload(0x40)
                let dst := splice(payloadOff, payloadLen, subPtr, subsCount, nsArg, buf)

                let success := call(gas(), target, callValue, buf, sub(dst, buf), 0, 0)
                if iszero(success) {
                    let rs := returndatasize()
                    returndatacopy(0x00, 0, rs)
                    revert(0x00, rs)
                }

                let endPos := dst
                if storeAsKey {
                    let rs := returndatasize()
                    if rs {
                        returndatacopy(buf, 0, rs)
                        let bufEnd := add(buf, rs)
                        if gt(bufEnd, endPos) { endPos := bufEnd }
                    }
                    tstoreFromMem(nsArg, storeAsKey, buf, rs)
                }
                mstore(0x40, and(add(endPos, 0x1f), not(0x1f)))

                newCur := cur
            }

            // ----- main body ------------------------------------------------

            let cur := data.offset
            let endCalldata := add(cur, data.length)

            let numCalls := shr(248, calldataload(cur))
            cur := add(cur, 1)

            for { let i := 0 } lt(i, numCalls) { i := add(i, 1) } {
                cur := runOne(ns, cur)
            }

            if iszero(eq(cur, endCalldata)) {
                // MalformedCalldata()
                mstore(0x00, 0xb95eb31b00000000000000000000000000000000000000000000000000000000)
                revert(0x00, 0x04)
            }
        }
    }

    function _tloadBytes(bytes6 key) private view returns (bytes memory value) {
        bytes32 headSlot = _memHeadSlot(key);
        uint256 len;
        assembly {
            len := tload(headSlot)
        }
        if (len == 0) return new bytes(0);
        bytes32 dataRoot = keccak256(abi.encode(headSlot));
        value = new bytes(len);
        uint256 chunks = (len + 31) / 32;
        for (uint256 i = 0; i < chunks; i++) {
            bytes32 slot = bytes32(uint256(dataRoot) + i);
            assembly {
                let word := tload(slot)
                mstore(add(value, add(0x20, mul(i, 0x20))), word)
            }
        }
    }

    receive() external payable {}
}
