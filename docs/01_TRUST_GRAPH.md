# SODAX Trust Graph — target: BNB `SpokeAssetManager` `0x348BE4…7Bc3`

> Resolved in both directions from the target. "Downstream" = what the target leans on.
> "Upstream" = what holds power over the target. Every named contract is saved as source
> (verified) or recovered behavior (unverified) — see the index at the bottom.

## 0. One-paragraph model
SODAX is a hub-and-spoke bridge + money market. **Spokes** (BNB, Arbitrum, Base, and others)
each run a `SpokeAssetManager` that custodies real user deposits and a `Connection` +
`RateLimit`. The **hub** on **Sonic (chain 146)** runs an `AssetManager` that mints/burns
1:1 "hub AssetTokens" and drives per-user `Wallet` contracts (arbitrary-call executors) that
interact with a money market (`Router`, `VaultToken`s). Cross-chain messages are authorized
either by a **2-of-2 validator signature set** (the `Connection` path) or, for some chains,
by a **NEAR Chain-Signatures MPC relay** (the `AssetManager` MPC path). The target BNB spoke
is served by the **Connection path only**.

## 1. The target and its money flow
```
              DEPOSIT (BNB user)                          WITHDRAW (to BNB user)
   user --transfer(token,to,amt)--> [BNB SpokeAssetManager 0x348B]   ^
        funds now custodied here (~$1.48M)                            | releases funds
                    |                                                 |
        connection.sendMessage ---> emits Message on                  |
                    |               [BNB Connection 0xA143->0xFA58]    |
                    v                                                  |
        (off-chain) 2-of-2 validators sign  <----------------+        |
                    |                                          \       |
                    v                                           \      |
   [Sonic HubAssetManager 0x60c5] .recvMessage(2of2) mints       \     |
        hub AssetToken (BNB-USDT 0x627c, etc.) to user's Wallet    \   |
                    |                                                \  |
        user acts in money market via Wallet (Router/Vault)          \ |
                    |                                                  \|
        HubAssetManager.transfer BURNS hub AssetToken --------> emits Message on
                                                                 [Sonic Hub Connection 0x4555->0xAa3b]
                                                                        |
                                            (off-chain) SAME 2-of-2 validators sign
                                                                        |
                    +---------------------------------------------------+
                    v
        anyone calls [BNB SpokeAssetManager].recvMessage(payload, 2of2 sigs)
                    |  require srcChainId==146 && srcAddress==hubAssetManager(0x60c5)
                    |  connection.verifyMessage(2of2)   <-- THE gate (no msg.sender check)
                    |  rateLimit.verifyWithdraw(token,amt)  <-- amount cap (BNB only; see below)
                    v
        SpokeAssetManager sends token/native to recipient
```
The target's `recvMessage` is **callable by anyone**; the only guards are (a) the 2-of-2
signature check inside `Connection.verifyMessage`, and (b) `RateLimit.verifyWithdraw`.

## 2. DOWNSTREAM — everything the target leans on
| # | what the code reaches | address (BNB) | resolved to | status |
|---|---|---|---|---|
| D1 | `connection` (stored) | `0xA143…8484` proxy | live impl `0xFA58…F262` | **unverified impl — recovered** (`recovered/bsc-connection-0xFA58`) |
| D2 | `rateLimit` (stored) | `0x3613…F9E7` proxy | impl `0x0a15…c319` `RateLimit` | verified source |
| D3 | `hubAssetManager` (stored, cross-chain counterparty) | `0x60c5…37C0` (Sonic) | impl `0xe71a…e843` `AssetManager` | verified source |
| D4 | custodied tokens (released in `recvMessage`) | USDT/USDC/ETH/BTCB + native BNB | see `docs/03_CONFIG_STATE.md` | canonical BNB tokens |
| D5 | libraries (`RLPEncode/Reader`, `AddressLib`, `TransferLib`, OZ) | in each source bundle | — | verified in-bundle |

`Connection.verifyMessage` (D1) is the single most important dependency: it is the withdrawal
authorization. Its live implementation is unverified — fully recovered in
`docs/07_RECOVERED_BEHAVIOR.md`.

## 3. UPSTREAM — everything that holds power over the target
| # | authority | address | power over the target | status |
|---|---|---|---|---|
| U1 | **Owner Safe** (owns SpokeAssetManager AND Connection) | `0x36BB…fd6f` (2-of-3 SafeL2 1.4.1) | UUPS-upgrade the spoke; `setConnection`/`setRateLimit`; on the Connection: `updateValidators` **instantly** (no timelock), upgrade, `withdrawFee` | verified (Safe) |
| U2 | **2-of-2 validators** | `0xDcadE7…b7c1`, `0x711572…38a2` | sign the messages that authorize every BNB withdrawal | off-chain keys (EOAs, txCount=0) |
| U3 | **RateLimit owner** | `0x6be3…E2E2` (EOA) | upgrade / pause / reconfigure the RateLimit; `pendingOwner`=Safe (not yet accepted) | EOA |
| U4 | **Hub AssetManager** (counterparty) | `0x60c5…37C0` | its outbound `transfer`/`BridgeRequest` is what a hub→BNB withdrawal message carries | verified |
| U5 | **Hub MPC callers** | `0x17a2…168D`, `0x47502d…d984` (EOAs) | mint hub AssetTokens for MPC-mode chains with **no signature check**; hub assets are convertible toward BNB withdrawals via the money market | off-chain, indirect |
| U6 | **NEAR Chain-Signatures MPC + relayer backend** | off-chain | produces/relays signatures; watches `BridgeRequest` | see `docs/05_OFFCHAIN_COMPONENTS.md` |

The worst-case upstream actor is **U1 (the Safe)**: because it owns *both* the spoke and the
connection, it can replace the validator set (U2) instantly and/or upgrade the spoke, i.e. it
can unilaterally authorize withdrawals. This is the "separate contract that holds power over
the token" pattern — the connection's validator set is mutable by the Safe with no delay.

## 4. Cross-chain and sibling systems reached from the hub
| what | address (Sonic) | role | status |
|---|---|---|---|
| Hub `Connection` | `0x4555…88eD` → `0xAa3b…2B61` | authorizes deposits INTO the hub; **same 2-of-2 validators** | impl verified `ConnectionV3` |
| `WalletFactory` | `0xA0ed…B544` → `0x0b45…Cf9A` | CREATE3 beacon; deterministic per-user `Wallet` | verified |
| `Wallet` impl | `0xB4C2…B59e` | **arbitrary-call executor**, gated by connection 2-of-2 or MPC | verified |
| `AssetToken` impl | `0xaEcB…0F07` | UUPS ERC20 mint/burn (owner = AssetManager) | **unverified — recovered** |
| hub AssetTokens (BNB) | USDT `0x627c…`, USDC `0x9D58…`, ETH `0x57fC…`, BTCB `0xD8A2…`, BNB `0x13b7…` | 1:1 spoke-asset representations | proxies → `0xaEcB` |
| Money market `Router` | `0xc339…f962` → `0x053d…5af1` | supply/borrow/swap routing (owner = **EOA** `0xB67e39…`) | verified |
| Money market `VaultToken` | `0xbDf1…e876` → `0xBA52…bee8` | yield vault for hub assets (owner = Safe) | verified |
| Intents/Solver | `0x6382…96ef` → `0xA5e0…FbE0` | intent settlement (owner = Safe) | **unverified — recovered** |

The money market (`Router`/`VaultToken`/Intents) is a **sibling** system: the `Wallet`
executes it via off-chain-constructed payloads, so it is *not* a hardcoded dependency of the
bridge, but it holds hub AssetTokens that are convertible to BNB withdrawals, so it is inside
the target's economic blast radius (bounded by the BNB `RateLimit` and the 2-of-2 gate).

## 5. Sister spoke deployments (same target address on other chains)
| chain | internal id | spoke impl | connection | rate limit | owner |
|---|---|---|---|---|---|
| **BNB** (target) | 4 | `0x79f9…F262` | `0xA143`→`0xFA58` (unverified) | `0x3613`→`0x0a15` | Safe `0x36BB` |
| Arbitrum | 23 | `0x6BC8…079B` (diff addr, same contract) | `0x4555`→`0x0287` (V3, verified) | `0x3919`→`0xeCef` | Safe `0x36BB` |
| Base | 30 | `0x79F9…F262` (same as BNB) | `0x4555`→`0x6958` (V3, verified) | `0x674A`→`0xEd6a` | Safe `0x36BB` |

Only the **BNB** connection runs an unverified implementation; Arbitrum/Base/hub connections
run verified `ConnectionV3`. All four chains share the same Safe owners and the same 2-of-2
validator set.

## 6. Source index (where each contract lives in this repo)
```
contracts/bsc/
  SpokeAssetManager-proxy_0x348B/         ERC1967Proxy shell (the target address)
  SpokeAssetManager-impl_0x79f9/          SpokeAssetManager (TARGET LOGIC, verified)
  RateLimit-impl_0x0a15/                  RateLimit (verified)
  Connection-impl-ConnectionV3-VERIFIED-REFERENCE_0x88f0/   OLDER cached V3 (NOT live)
contracts/sonic/
  HubAssetManager-proxy_0x60c5/ + -impl_0xe71a/   AssetManager (MPC-relay, verified)
  HubConnection-proxy_0x4555/  + -impl_0xAa3b/     ConnectionV3 (verified)
  WalletFactory-impl_0x0b45/                        WalletFactory (verified)
  Wallet-impl_0xB4C2/                               Wallet executor (verified)
  HubAssetToken-example-USDT-proxy_0x627c/          hub AssetToken proxy shell
  money-market/Router-impl_0x053d/                  Router (verified)
  money-market/VaultToken-impl_0xBA52/              VaultToken (verified)
contracts/arbitrum/  SpokeAssetManager-impl_0x6BC8, Connection-impl-ConnectionV3_0x0287, RateLimit-impl_0xeCef
contracts/base/      SpokeAssetManager-proxy_0x348B, Connection-impl-ConnectionV3_0x6958, RateLimit-impl_0xEd6a
recovered/           bsc-connection-0xFA58 (LIVE gate), sonic-assettoken-0xaEcB, sonic-intent-0x6382D6
```
Full machine-readable map: `../registry.json`.
