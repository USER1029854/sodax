# Live Configuration State (read from chain, 2026-08-16)

The parameter values the code's correctness depends on, and flags where they look inconsistent.

## Target BNB SpokeAssetManager `0x348B`
| param | value | meaning |
|---|---|---|
| `connection` | `0xA143…8484` | withdrawal-gate contract |
| `rateLimit` | `0x3613…F9E7` | amount limiter |
| `hubAssetManager` | `0x60c5…37C0` | the ONLY accepted message source (Sonic) |
| `hubChainId` | **146** | Sonic; `recvMessage` requires `srcChainId==146` |
| `owner` / `pendingOwner` | Safe `0x36BB` / `0x0` | — |

## BNB Connection `0xA143` (live impl `0xFA58`)
| param | value |
|---|---|
| internal `chainId` | **4** (SODAX id for BNB, ≠ EVM 56) |
| `connSn` (outbound counter) | 28460 |
| `getValidatorThreshold` | **2** |
| `listValidators` | `0xDcadE7…b7c1`, `0x711572…38a2` |

## BNB RateLimit `0x3613` — token-bucket config  ⚠️ INCONSISTENCY
`verifyWithdraw` **returns early (no limit) when `ratePerSecond == 0`**. Live values:

| token | `ratePerSecond` | `maxAvailable` | effective cap | spoke balance now |
|---|---|---|---|---|
| native BNB | 2,854,699,308,333,333 (~246 BNB/day) | 102.769 BNB | **~102.77 BNB (~$60k)** | 340.77 BNB |
| USDT | **0** | 0 | **NONE** | 24,022 |
| USDC | **0** | 0 | **NONE** | 19,330 |
| ETH | **0** | 0 | **NONE** | 84.14 |
| BTCB | **0** | 0 | **NONE** | 0.32 |

**Flag:** the RateLimit only meaningfully constrains **native BNB**. For every ERC-20
(USDT, USDC, ETH, BTCB) `ratePerSecond=0`, so `verifyWithdraw` short-circuits and imposes **no
cap** — the entire ERC-20 balance can leave in a single `recvMessage` if the 2-of-2 gate is
satisfied. The rate limiter is defense-in-depth for BNB only; it is a no-op for the ERC-20 TVL.
Also note the native cap (102.77 BNB) is **less than the current native balance (340.77 BNB)**,
so even native withdrawals are only partially throttled per window.
(Raw: `../evidence/bsc_ratelimit_configs.json`.)

## BNB RateLimit cross-chain admin config
| param | value | note |
|---|---|---|
| `hubChainId` | 146 | source chain for admin messages |
| `hubManager` | `0x8417…cb77` (Sonic) | accepted admin-message source (≠ the spoke's `hubAssetManager` `0x60c5`) |
| `hubAdmin` | `0x6be3…E2E2` | may set hubAdmin/hubSigners/limits via signed payloads |
| `getHubSigners` | `[0x8fef11…ea89]` | may sign RateLimit/Pause payloads |
| `assetManager` | `0x348B…7Bc3` | only this may call `verifyWithdraw` |

## Hub AssetManager `0x60c5` config
| param | value |
|---|---|
| `connection` | `0x4555…88eD` |
| `walletFactory` | `0xA0ed…B544` |
| `assetImplementation` | `0xaEcB…0F07` (unverified AssetToken impl) |
| `spokeAssetManager[4]` (BNB) | `0x348B…7Bc3` |
| `relayMode[4]` (BNB) | **Connection** (0) |
| `relayMode` MPC (=1) chains | 66, 728126428 (Tron) only |
| `isMpcCaller` | `0x17a2…168D`, `0x47502d…d984` = true |

## Registered spoke chains on the hub (internal id → manager, relay mode)
```
 1  Connection  0x914cfa…09c  (32-byte, non-EVM — likely ICON)
 2  Connection  0x39e77f…59b4 (EVM)
 4  Connection  0x348be4…7bc3 (BNB — TARGET)
 5  Connection  0x348be4…7bc3 (same addr as BNB — duplicate/legacy id)
 6  Connection  0x5bdd1e…af86 (EVM)
23  Connection  0x348be4…7bc3 (Arbitrum)
30  Connection  0x348be4…7bc3 (Base)
66          MPC 0x0066…0000 (placeholder)
728126428   MPC 0x0728126428…0000 (Tron placeholder)
```
**Flag:** chains 4 and 5 both map to the same BNB spoke address `0x348B`. A message from the
hub tagged as internal chain 5 would still target the BNB spoke; worth confirming this
duplicate registration is intentional (it widens the set of `(srcChainId)` values the hub will
accept for that manager).

## Hub AssetToken decimals
Every hub AssetToken (`AssetToken.decimals()`) returns **0**, while the underlying spoke tokens
have 18/6 decimals. Accounting scaling between spoke amount and hub unit lives off the
AssetToken (in the money market / payload construction) — verify the scaling is applied
consistently there.
