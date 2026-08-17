# SODAX SpokeAssetManager — Audit Source Bundle

Audit-ready source tree + live-state evidence for the target contract and its complete
on-chain trust graph, resolved in both directions. Assembled for a security review; **no
exploitability judgement is made here** — the goal is that nothing bearing on the target is
unread, unrecovered, or unnamed.

## Target
| | |
|---|---|
| Address | `0x348BE44F63A458be9C1b13D6fD8e99048F297Bc3` |
| Chain | BNB Chain (56) — same proxy also live on Arbitrum & Base |
| Role | **SpokeAssetManager** (ERC1967 UUPS proxy) — custodies spoke-side deposits |
| System | SODAX — hub-and-spoke cross-chain bridge + money market; **hub on Sonic (146)** |
| Holdings (BNB, live) | ~340.8 BNB, 84.1 ETH, 24,022 USDT, 19,330 USDC, 0.32 BTCB + dust |

## How withdrawals work (why the graph looks the way it does)
`SpokeAssetManager.recvMessage()` releases custodied funds and has **no `msg.sender` check**.
Its only guards are `connection.verifyMessage()` (a **2-of-2 validator signature** scheme) and
`rateLimit.verifyWithdraw()` (an amount cap). Safety therefore depends on the Connection's
validator set and the RateLimit config — not on caller identity — exactly as the discovery note
warned. Deposits/withdrawals round-trip through the Sonic hub, which mints/burns 1:1 hub
"AssetTokens" and drives per-user arbitrary-call `Wallet`s.

## Headline findings (all evidenced inside)
1. **The live withdrawal gate is UNVERIFIED.** BNB Connection proxy `0xA143` delegates to
   `0xFA58…` (unverified); BscScan still shows a **stale** older impl `0x88f0`. Recovered: it is
   `ConnectionV3 + withdrawFee()`, **99.1% byte-identical to the VERIFIED Arb/Base copies**, and
   its gate holds under simulation. → `docs/07`, `recovered/bsc-connection-0xFA58/`.
2. **Rate limiter is a no-op for every ERC-20.** USDT/USDC/ETH/BTCB have `ratePerSecond=0`; only
   native BNB is throttled (and its cap < balance). → `docs/03`.
3. **One 2-of-3 Safe owns everything and can replace the validator set instantly (no timelock).**
   Same Safe address + owners on all four chains; it owns both the spoke and the connection.
   → `docs/02`.
4. **A single 2-of-2 key set secures the entire system** (identical validators on every chain +
   the hub). Both are EOAs that have never transacted — pure off-chain signers. → `docs/05`.
5. **A NEAR-MPC relay can mint hub assets with no signature check** for MPC-mode chains
   (currently Tron + chain 66); two active EOA `isMpcCaller`s. Indirect exposure to BNB via the
   shared money market. → `docs/05`.
6. **Shared building blocks are genuine** — OZ 5.1.0 files byte-identical to upstream npm; Safe is
   canonical SafeL2 1.4.1. → `docs/06`.

## Read this repo in this order
| doc | contents |
|---|---|
| [`docs/01_TRUST_GRAPH.md`](docs/01_TRUST_GRAPH.md) | the map: money-flow diagram, downstream + upstream tables, source index |
| [`docs/02_AUTHORITY_STATE.md`](docs/02_AUTHORITY_STATE.md) | live owners, Safe config, validators, proxy→impl truth |
| [`docs/03_CONFIG_STATE.md`](docs/03_CONFIG_STATE.md) | live params: rate limits, relay modes, chain registry, decimals |
| [`docs/04_UNRESOLVED.md`](docs/04_UNRESOLVED.md) | explicit open list — each with what it might hide |
| [`docs/05_OFFCHAIN_COMPONENTS.md`](docs/05_OFFCHAIN_COMPONENTS.md) | validators, NEAR MPC, relayer, hub chain — decisions + evidence |
| [`docs/06_INTEGRITY_CHECKS.md`](docs/06_INTEGRITY_CHECKS.md) | upstream diffs (OZ/Safe) and cross-chain bytecode equivalence |
| [`docs/07_RECOVERED_BEHAVIOR.md`](docs/07_RECOVERED_BEHAVIOR.md) | the unverified contracts, recovered from bytecode + simulation |
| [`docs/08_SECURITY_AUDIT.md`](docs/08_SECURITY_AUDIT.md) | **security audit**: verdict, full entry-point enumeration, state-dependency/composition map, off-chain boundary |

## Layout
```
contracts/{bsc,sonic,arbitrum,base}/   full verified source of every reached contract
recovered/                             bytecode/selector/simulation recovery for unverified impls
evidence/                              raw JSON: holdings, rate-limit configs, simulations, relay txs
registry.json                          machine-readable map of every address
tools/                                 the Python used to resolve/probe/simulate (reproducible)
```
Proxies are resolved to the implementation that actually runs (live EIP-1967 slot, not the
explorer's cached field). Verified contracts are saved as real, compilable source trees; the
three unverified value-path contracts are recovered under `recovered/`.

## Provenance
Sonic uses the Etherscan V2 API (chain 146) which serves logs on the free tier; BNB serves only
the `contract` module, so BNB token-flow used public RPC + a curated/hub-registry probe. All
addresses were re-derived on-chain on 2026-08-16.
