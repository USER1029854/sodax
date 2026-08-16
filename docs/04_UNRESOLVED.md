# Unresolved — what remains genuinely open, and what each item might hide

Ordered by how much it bears on the target's security. "Bounded by" = the evidence that caps the
risk; "Open question" = what an auditor still cannot answer from on-chain data alone.

## A. Contracts not fully resolved
| # | item | why it matters | status / bounded by | open question |
|---|---|---|---|---|
| A1 | BNB Connection live impl `0xFA58…` unverified | it IS the withdrawal gate | recovered = ConnectionV3+`withdrawFee`; 99.1% byte-identical to **verified** Arb/Base copy; behavior confirmed by simulation | the 60/6779 differing bytes vs the verified Arb copy are not line-mapped — a hidden change in that delta can't be 100% excluded without verification |
| A2 | Intents/Solver impl `0xA5e0…` (behind `0x6382D6`) unverified | holds hub AssetTokens convertible to BNB withdrawals | recovered selectors (Ownable2Step+UUPS, refs assetManager/walletFactory, `intentStates`) | 6 selectors unresolved; full logic (esp. who can move its funds) unknown |
| A3 | `0xef0Ad93cAdD474751004b513047C09ac35Ad0254` unverified | co-located with the money market | recovered: 379-byte `beacon()`-only BeaconProxy | which beacon/impl it points to, its role |
| A4 | AssetToken impl `0xaEcB…` unverified | mint/burn of every hub asset | recovered = complete selector match to verified `AssetToken.sol`; owner=AssetManager | none material (low residual) |
| A5 | Money-market internals: `Router` logic, `VaultToken` logic, **price oracle**, interest-rate model, liquidation params | governs whether hub assets can be borrowed and thus converted to BNB withdrawals | Router/VaultToken **source saved & verified**; but not deep-audited; **the oracle/price source was not identified** | a money-market solvency/oracle bug is convertible to spoke loss; the pricing source that bounds borrowing is unmapped |
| A6 | Other spokes: chain 1 `0x914cfa…` (32-byte, non-EVM/likely ICON), chain 2 `0x39e77f…`, chain 6 `0x5bdd1e…` | they deposit INTO the shared hub; a compromised sibling connection can mint hub assets | named + relay mode (all Connection); each likely shares the same 2-of-2 | their source (esp. non-EVM chain 1) not fetched; their connection/validators not individually confirmed |

## B. Off-chain components (cannot be resolved on-chain — see `05_OFFCHAIN_COMPONENTS.md`)
| # | item | controls | open question |
|---|---|---|---|
| B1 | 2-of-2 validators `0xDcadE7…`, `0x711572…` | every withdrawal authorization, system-wide | who operates the keys; is it truly threshold/MPC or two hot keys; key-custody model. Evidence: both are EOAs with txCount=0 (pure signers). |
| B2 | NEAR Chain-Signatures MPC + callers `0x17a2…`, `0x47502d…` | mint hub assets for MPC chains with no on-chain signature | the NEAR MPC contract/account, its signing quorum, how `depositId`s are attested |
| B3 | Relayer backend | delivery/ordering/`dstChainId` routing | who runs it; can routing mislabel a destination (see D-flags) |
| B4 | Hub (Sonic) honesty + payload constructor | the entire basis the validators sign over | reorg/finality assumptions; who builds the arbitrary `Wallet` payloads |

## C. Authorities whose real-world custody is unknown (all EOAs)
| # | key | power | note |
|---|---|---|---|
| C1 | Safe owners `0x749B…`, `0x0A3B…`, `0x9920…` (2-of-3) | upgrade/reconfigure the entire system, replace validators instantly | 3 plain EOAs; hardware/custody unknown; **no timelock** |
| C2 | RateLimit owner `0x6be3…` (EOA) | upgrade/pause/reconfigure BNB RateLimit | single key; `pendingOwner`=Safe but transfer **not accepted** |
| C3 | Money-market Router owner `0xB67e39…` (EOA, txCount≈267k) | owns the Router | single high-activity hot key owning a core money-market contract |

## D. Configuration flags to confirm (see `03_CONFIG_STATE.md`)
- **D1 — ERC-20s have NO rate limit.** USDT/USDC/ETH/BTCB have `ratePerSecond=0`, so the RateLimit
  is a no-op for them; only native BNB is throttled (and its cap < current balance). Confirm this
  is intended.
- **D2 — chain-id aliasing.** The spoke address `0x348B` is registered/routed under internal ids
  4, 5 and 24; the hub emits withdrawals to `dst=24` while the BNB connection's own `chainId()`=4.
  `verifyMessage` binds to the receiving connection's `chainId`, so confirm the off-chain signer
  computes the correct hash and that no cross-id combination authorizes an unintended withdrawal.
- **D3 — duplicate chain 5.** `spokeAssetManager[5]` == `spokeAssetManager[4]` == BNB spoke; confirm
  this legacy/duplicate registration cannot be abused as a second accepted `srcChainId`.

## E. Data-availability limits hit during resolution
- **E1 — BscScan free tier blocks the `account`/`logs` modules on BNB** (only `contract` works), so
  BNB token-flow enumeration used RPC + a curated/hub-registry probe rather than full log history.
- **E2 — TVL reconciliation.** On-chain BNB-spoke holdings sum to ~$0.5–0.7M (native BNB 340.8,
  ETH 84.1, USDT 24k, USDC 19.3k, BTCB 0.32, + dust). The quoted $1.48M likely aggregates the
  BNB+Arbitrum+Base deployments (and/or different pricing); it was not reproduced from BNB alone.
- **E3 — BNB public archive is pruned**, so historical state/log backfill (e.g. full
  `TokenConfigUpdated` history, deployment blocks) was not exhaustively walked.
