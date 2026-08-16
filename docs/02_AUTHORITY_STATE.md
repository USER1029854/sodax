# Live Authority State (read from chain, 2026-08-16)

Every privileged role as it actually is right now, not as the code declares it.

## Ownership / admin
| contract | chain | role | current holder | type | notes |
|---|---|---|---|---|---|
| SpokeAssetManager `0x348B` | BNB | `owner` (Ownable2Step) | `0x36BB…fd6f` | **Safe 2-of-3** | can UUPS-upgrade, setConnection, setRateLimit |
| Connection `0xA143` | BNB | `owner` (Ownable) | `0x36BB…fd6f` | **Safe 2-of-3** | can `updateValidators` instantly, upgrade, `withdrawFee` |
| RateLimit `0x3613` | BNB | `owner` (Ownable2Step) | `0x6be3…E2E2` | **EOA** | `pendingOwner`=Safe `0x36BB` (NOT yet accepted) |
| RateLimit `0x3613` | BNB | `hubAdmin` | `0x6be3…E2E2` | EOA | cross-chain admin identity for rate-limit messages |
| HubAssetManager `0x60c5` | Sonic | `owner` (Ownable2Step) | `0x36BB…fd6f` | **Safe 2-of-3** | upgrade, setMpcCaller, setRelayMode, configureAssetManager, overrideToken, upgradeToken |
| Hub Connection `0x4555` | Sonic | `owner` | `0x36BB…fd6f` | **Safe 2-of-3** | updateValidators instantly, upgrade |
| WalletFactory `0xA0ed` | Sonic | `owner` | `0x36BB…fd6f` | **Safe 2-of-3** | updateWalletImplementation (changes ALL user wallets — it's a beacon) |
| Money-market Router `0xc339` | Sonic | `owner` | `0xB67e39…8C87` | **EOA** (txCount≈267k) | high-activity operational EOA |
| VaultToken `0xbDf1` | Sonic | `owner` | `0x36BB…fd6f` | **Safe 2-of-3** | |
| Intents/Solver `0x6382` | Sonic | `owner` | `0x36BB…fd6f` | **Safe 2-of-3** | unverified impl |
| Arb / Base spokes + connections | Arb/Base | `owner` | `0x36BB…fd6f` | **Safe 2-of-3** | same Safe address & owners |

## The Safe `0x36BB43bED1338Ab7D9F07e06bF5e330D4FdBfd6f` (identical on BNB, Sonic, Arbitrum, Base)
- Singleton: `0x29fcB43b46531BcA003ddC8FCB67FFE91900C762` — **canonical SafeL2 v1.4.1** (byte-identical to Ethereum mainnet; see `06_INTEGRITY_CHECKS.md`)
- Fallback handler: `0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99` — canonical CompatibilityFallbackHandler 1.4.1
- **Threshold: 2 of 3.** Guard: none. Modules: none.
- Owners (same on all four chains):
  - `0x749B50a054fe23b497F10850239e50335247F030` (EOA)
  - `0x0A3BFaceE82650fD7E538829842aAE97c40c8bb2` (EOA)
  - `0x9920c45570dC76ACb48b215308B7D3791E3518ce` (EOA)
- BNB Safe `nonce` = 8.
- **No timelock anywhere in the system** — a 2-of-3 Safe signature takes effect immediately,
  including validator-set replacement on any Connection.

## Message-authorization authorities
| authority | value | scope |
|---|---|---|
| Connection validators (BNB `0xA143`) | `[0xDcadE7…b7c1, 0x711572…38a2]`, threshold **2** | authorize withdrawals INTO BNB |
| Connection validators (Sonic hub `0x4555`) | `[0xDcadE7…b7c1, 0x711572…38a2]`, threshold **2** | authorize deposits INTO the hub |
| Connection validators (Arb `0x0287`, Base `0x6958`) | same pair, threshold 2 | into Arb / Base |
| Hub `isMpcCaller` | `0x17a298…168D`=true, `0x47502d…d984`=true | can mint hub AssetTokens for MPC-mode chains with no signature |
| RateLimit `hubSigners` (BNB) | `[0x8fef11…ea89]` | may sign rate-limit admin / pause payloads |

**Single validator set for the whole system.** The exact same two addresses are the 2-of-2 on
every Connection instance across all four chains and the hub. Compromise of these two keys is
compromise of every spoke's withdrawal gate simultaneously.

## Proxy → implementation (what each proxy actually points to, live)
Read from EIP-1967 slot `0x360894…382bbc`, not from Etherscan's cached field.
| proxy | Etherscan-cached impl | **live impl (slot)** | match? |
|---|---|---|---|
| BNB Connection `0xA143` | `0x88f0…4ab02` (ConnectionV3, verified) | **`0xFA58…F262` (unverified)** | **NO — cache stale** |
| BNB Spoke `0x348B` | `0x79f9…F262` | `0x79f9…F262` | yes |
| BNB RateLimit `0x3613` | `0x0a15…c319` | `0x0a15…c319` | yes |
| Sonic HubAssetMgr `0x60c5` | `0xe71a…e843` | `0xe71a…e843` | yes |
| Sonic HubConnection `0x4555` | (not flagged as proxy) | `0xAa3b…2B61` (ConnectionV3) | n/a |

## Pause / liveness
- BNB RateLimit `paused` = **false** (live).
- No pause switch exists on the SpokeAssetManager or Connection themselves.
