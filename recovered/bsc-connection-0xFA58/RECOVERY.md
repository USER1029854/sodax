# Recovered behavior — BNB Connection live implementation `0xFA5859156bce2617D7152DbD8108fd81eCb96C2A`

**Why this matters:** the BNB `SpokeAssetManager` releases funds in `recvMessage()` (which has **no `msg.sender` check**) only after `connection.verifyMessage(...)` returns. That call lands in **this** implementation. The connection proxy `0xA143488cDc5B74B366231E6A4d5a55A2D9Dc8484` currently delegates here. This implementation is **UNVERIFIED** on BscScan, and it is **not** the implementation BscScan shows under "Read as Proxy".

## The Etherscan stale-cache trap
| what | address | verified | size | note |
|---|---|---|---|---|
| **live** impl (EIP-1967 slot) | `0xFA58…F262` | **NO** | 6832 B | what actually runs |
| Etherscan "Implementation" field | `0x88f03d1b…4ab02` = `ConnectionV3` | yes | 7224 B | **STALE** — older build, no `withdrawFee()` |

Reading the verified `0x88f0` source and assuming it is live would be wrong. The live slot was read directly with `eth_getStorageAt(proxy, 0x360894…382bbc)`.

## Function set recovered from bytecode (dispatcher parse)
19 external selectors, all matching `ConnectionV3` **plus one addition**:
```
verifyMessage(uint256,bytes,uint256,bytes,bytes[])  0xdcbfdcfc
sendMessage(uint256,bytes,bytes)                    0x6ea9cec9
updateValidators(bytes[],uint8)                     0xcbd856fb
listValidators() / isValidator(address)             0x68d4e544 / 0xfacd743b
getValidatorThreshold() / setValidatorThreshold     0xfe434e0c / 0x15915d99
getReceipt(uint256,uint256)                          0x43701f69
chainId() / connSn() / initialize(uint256)          0x9a8a0592 / 0x99f1fca7 / 0xfe4b84df
owner()/transferOwnership/renounceOwnership          0x8da5cb5b / 0xf2fde38b / 0x715018a6
upgradeToAndCall / proxiableUUID / UPGRADE_INTERFACE  0x4f1ef286 / 0x52d1902d / 0xad3cb1cc
getImplementation()                                  0xaaf10f42
withdrawFee()   <-- NEW vs 0x88f0 ConnectionV3        0xe941fa78
```

## Cross-chain equivalence (the real source is verified on sister chains)
The **same** ConnectionV3-with-`withdrawFee` source is **verified** on Arbitrum (`0x0287e6bB…9c42`) and Base (`0x6958a4CB…b92F`). Runtime bytecode with trailing CBOR metadata stripped:

| impl | chain | verified | stripped len | 
|---|---|---|---|
| `0xFA58…F262` | BNB (live) | no | 6779 B |
| `0x0287…9c42` | Arbitrum | **yes** | 6779 B |
| `0x6958…b92F` | Base | **yes** | 6779 B |

`0xFA58` vs Arb `0x0287`: **identical length, 60 of 6779 bytes differ (99.1% identical)**. The 60 scattered bytes are consistent with independent compilation of the same source on a different chain (path/metadata-dependent constants); Arb vs Base also differ by a similar margin despite both being verified `ConnectionV3`. **Authoritative readable source for this live impl: `contracts/arbitrum/Connection-impl-ConnectionV3_0x0287` (verified, includes `withdrawFee()`).** The BNB `0x88f0` copy is kept only as the older cached reference.

Residual: the exact 60-byte delta was not resolved to individual source lines; behavior below was instead confirmed empirically.

## Empirical behavior — simulated from an arbitrary unprivileged address `0x…DeaDBeef`
(`eth_call` against live BNB state; full log in `../../evidence/simulations/bsc_connection_spoke.json`)

| call (from unprivileged EOA) | result | meaning |
|---|---|---|
| `verifyMessage(146, hubAM, sn, payload, [])` | REVERT `"Not enough signatures passed"` | empty-sig withdrawals blocked |
| `verifyMessage(…, [garbage,garbage])` | REVERT `"Invalid signature 'v' value"` | garbage sigs rejected |
| `updateValidators([...],1)` | REVERT `OwnableUnauthorizedAccount` | validator-set replacement is owner-only |
| `setValidatorThreshold(1)` | REVERT `OwnableUnauthorizedAccount` | threshold is owner-only |
| `withdrawFee()` | REVERT `OwnableUnauthorizedAccount` | fee withdrawal is owner-only |
| `upgradeToAndCall(dead,'')` | REVERT `OwnableUnauthorizedAccount` | UUPS upgrade is owner-only |
| `sendMessage(146, hubAM, payload)` | **SUCCESS** | anyone may emit an outbound Message (no value required) |

**Conclusion:** the live impl behaves as `ConnectionV3` (2-of-`threshold` validator-signature gate on `verifyMessage`, owner-gated admin) plus an owner-only `withdrawFee()`. The withdrawal gate holds against unprivileged callers. See `docs/07_RECOVERED_BEHAVIOR.md`.
