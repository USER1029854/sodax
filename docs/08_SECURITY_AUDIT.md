# SODAX Security Audit — SpokeAssetManager and its trust graph

Scope: the contracts in this repo — BNB `SpokeAssetManager` (target) and everything it reaches:
`ConnectionV3` (live withdrawal gate), `RateLimit`, hub `AssetManager`, `Wallet`,
`WalletFactory`, `AssetToken`, and the money-market siblings `VaultToken` and `Router`.
Adversary model: hostile, unprivileged, flash-loans, many addresses, atomic multi-step,
hostile-but-standard tokens, unlimited patience. Privileged-party misuse and pure
ordering/front-running are out of scope except where a code flaw is merely cashed out through them.

## Verdict
**No unprivileged on-chain path was found that takes value or seizes control.** Every
value-moving entry point is either (a) gated by the off-chain 2-of-2 validator signature checked
in `ConnectionV3.verifyMessage`, (b) gated by an off-chain-authorized `isMpcCaller`, (c) gated by
`onlyOwner`/`onlyAuthorized`, or (d) moves only the caller's own funds / a committed intent
refunded to its origin. The two passes (surface enumeration + composition) are below.

**This is a conditional pass, and the conditions are not on-chain.** The system's safety reduces
almost entirely to off-chain trust and to deployed configuration:
- **T-1 (dominant).** Every spoke withdrawal and every hub credit is authorised by a **2-of-2
  signature from the same two keys** (`0xDcadE7…`, `0x711572…`) on every chain. The on-chain
  verification is correct; there is no on-chain second factor. Two-key compromise = drain of
  every spoke. These keys are off-chain (both EOAs, txCount=0) and their custody is unverifiable
  from chain. A 2-of-3 Safe can replace them instantly (no timelock).
- **T-2.** `isMpcCaller` EOAs mint hub assets and drive user wallets for MPC-mode chains with **no
  signature check at all**. Correctly scoped on-chain to MPC-mode chains (BNB/Arb/Base unaffected),
  but a compromised MPC caller drains all MPC-mode-chain value.
- **C-1.** The ERC-20 rate limits are `0` (disabled); only native BNB is throttled. If the 2-of-2
  ever mis-signs, nothing on-chain caps ERC-20 loss.

None of T-1/T-2/C-1 is a *bug* — they are the trust boundary. They are stated here because a clean
on-chain result would otherwise imply a safety it does not have. Details in §Off-chain boundary.

## System model — what backs value, where it moves, who may move it
- **Spoke custody.** `SpokeAssetManager` (BNB) holds real user deposits. Value leaves only through
  `recvMessage`, which requires `connection.verifyMessage(2-of-2)` + `rateLimit.verifyWithdraw`.
- **Hub representation.** Each spoke asset has a hub `AssetToken` (mint/burn, owner = `AssetManager`,
  `decimals()=0`, units = spoke smallest-unit). Deposit ⇒ `AssetManager` mints; withdrawal ⇒
  `AssetManager.transfer` burns and messages the origin spoke. Hub tokens are **chain-locked**:
  `assetInfo[token].chainID` fixes which spoke a burn withdraws to.
- **Hub wallets.** `WalletFactory` (CREATE3 beacon) gives each `(chainId,user)` a deterministic
  `Wallet` (arbitrary-call executor) driven only by a 2-of-2 message or an MPC caller.
- **Money market (sibling).** `VaultToken` (multi-USDT basket) and `Router` (solver executor,
  `onlyAuthorized`) consume hub tokens. Reached via off-chain-built `Wallet` payloads, not hard
  dependencies of the bridge.

**Core invariants honest users rely on**
1. Spoke funds leave only under a valid 2-of-2 message bound to (this spoke, this chain, this
   payload). — Holds on-chain (§Artifact B, C-flows).
2. Hub token supply per asset = deposits − withdrawals (no unbacked mint). — Holds: only
   `AssetManager` mints, only on a verified message or an MPC caller.
3. A user can only drive their own hub wallet / withdraw their own tokens. — Holds: `from` is bound
   to the real depositor; wallets keyed by `(chainId,from)`; hub tokens chain-locked.
4. `VaultToken`: 1e18 vault tokens = $1 for every supported token, and the backing surplus
   `(reserves − supply)` is preserved by deposit/withdraw. — Holds given the config invariant
   `cfgDec == spokeDecimals` (verified for all reachable tokens; see C-4).

## Findings / observations (ranked; classified per the brief's two bars)
No item below is a confirmed unprivileged on-chain theft or control-seizure. They are the trust
boundaries, one config-dependent risk that could not be fully killed, and low-severity/liveness items.

### O-1 (boundary, critical) — Withdrawal authority is a single off-chain 2-of-2, no on-chain backstop
`SpokeAssetManager.recvMessage` has no `msg.sender` check; the sole authority is
`ConnectionV3.verifyMessage`, which is a correct 2-of-`threshold` distinct-validator ECDSA check
(threshold=2, validators=2). The same two keys secure BNB, Arbitrum, Base and the hub. What would
go wrong if the off-chain assumption is false: anyone with both keys forges a withdrawal for any
recipient/amount and drains the spoke (ERC-20s uncapped, C-1). Not fixable on-chain without adding
a second factor (timelock on validator changes, per-asset caps, independent watcher). **In scope to
state, not an on-chain bug.**

### O-2 (boundary, high) — MPC relay mints/executes with no signature
`AssetManager.recvMessage(…,bytes32 depositId,…)` (onlyMpcCaller) mints hub tokens with no
signature; `Wallet.recvMessage(…MPC…)` executes arbitrary calls for MPC-mode wallets. On-chain
scoping (`relayMode[srcChainId]==MPC`) correctly walls this off from BNB/Arb/Base. A compromised
MPC-caller EOA drains all MPC-mode-chain value (Tron, chain 66) and any hub asset fungible with it.

### O-3 (config, medium) — ERC-20 rate limits are disabled
`RateLimit.tokenConfigs[USDT/USDC/ETH/BTCB].ratePerSecond == 0`, so `verifyWithdraw` returns early:
**no cap** on those (the bulk of ERC-20 TVL). Only native BNB is throttled (cap 102.77 BNB, itself
below the 340 BNB balance). This makes the rate-limiter a no-op as a defence-in-depth backstop for
ERC-20s. Not exploitable alone (still needs the 2-of-2), but it removes the only on-chain limiter.

### O-4 (config-dependent economic; COULD NOT be killed, COULD NOT be confirmed) — VaultToken decimals invariant on exotic chains
`VaultToken` is a fungible multi-asset vault; deposit-A/withdraw-B is intended and safe **iff every
supported token satisfies `cfgDec == spokeDecimals` and is $1**. If any token has
`cfgDec < realSpokeDecimals`, depositing it over-mints vault tokens by `10^(realDec−cfgDec)`, then
withdrawing a correctly-configured USDT drains the vault — a disproportionate, stake-independent
economic exploit. I verified the invariant **holds for every on-chain-reachable token** (BNB/Arb/
Base/Optimism/Avalanche/Ethereum USDT/USDC; BNB-USDT cfgDec=18=real). Three tokens sit on non-EVM
or unidentified chains (Injective peggy-USDT, an Aptos/Sui USDT move-coin, an ICON/Solana token,
and `0x87f73744`/internal-chain-26745 `USDT0`) whose real decimals I **could not read from chain**.
They are USDT variants (conventionally 6 = cfgDec), and each holds trivial vault balance today, so
this is a **risk to verify, not a confirmed finding**. Minimal check: for each supported token,
confirm on its native chain that `decimals() == cfgDec`. If any exceeds it, O-4 becomes a live
economic drain of the ~$150k vault.

### O-5 (liveness/low) — `RateLimit.pause(bytes)` is permissionless given any signed Pause payload
`pause(bytes payload)` skips `connection.verifyMessage` and needs only an inner `hubAdmin`/
`hubSigner` signature over the payload. Replay is keyed by `deadline`, so a single leaked
hubSigner-signed Pause message (future deadline) can be relayed by anyone to pause a RateLimit — and,
being un-chain-bound, replayed to each chain's RateLimit once. Effect is DoS of withdrawals only
(unpause is `onlyOwner`); no theft. Needs a genuine signed message to exist.

### O-6 (low) — `Wallet.revertStored` is a permissionless cancel of a stored intent
Anyone may call `revertStored(callHash)` for any stored call; it refunds the original depositor
(`transfer.from`) and burns the wallet's own tokens. No cross-user theft (refund goes to origin,
keyed per-wallet), but a third party can cancel a user's pending intent (griefing). Bounded.

### O-7 (latent, not reachable) — `getMessageHash` packs three dynamic `bytes` with `encodePacked`
`abi.encodePacked(connSn, srcChainId, dstChainId, srcAddress, dappAddr, _msg)` concatenates
`srcAddress ++ dappAddr ++ _msg` without delimiters (hash-collision surface). Not reachable in any
current consumer: the spoke pins `srcAddress` and `dappAddr` to fixed 20-byte values with `_msg`
last (no trailing ambiguity); the wallet constrains `srcAddress` to the CREATE3 preimage of itself
(collision would require a keccak preimage clash). Note for any future consumer that lets
`srcAddress` vary in length. (Also: `recoverSigner` accepts high-`s` malleable signatures — harmless
here because signers are de-duplicated by recovered address and no logic keys on signature bytes.)

---
# Artifact A — Complete external entry-point enumeration
Every externally-reachable function in every in-scope contract, with its guard and a one-line
reason it is not an unprivileged exploit. Inherited OZ functions (ERC20 / Ownable2Step / UUPS /
Pausable) are included. `view`/`pure` getters are listed compactly at each contract's end.

## SpokeAssetManager (BNB target) — `0x79f9…` behind proxy `0x348B…`
| fn | guard | why safe |
|---|---|---|
| `transfer(token,to,amount,data)` payable | none (open) | moves only caller's own funds in; sends a hub message. Native: `msg.value≥amount` (`InsufficientValue`); ERC-20: `safeTransferFrom(caller)`. No value gained. |
| `recvMessage(srcChainId,srcAddr,connSn,payload,sigs)` | `connection.verifyMessage` (2-of-2) + `srcChainId==146` + `srcAddr==hubAssetManager` + `rateLimit.verifyWithdraw` | releases funds only under a valid 2-of-2 message bound to this spoke (O-1). Replay-blocked by connection `receipts[srcChainId][connSn]`. No reentrancy gain (receipt+rateLimit updated before transfer). |
| `setRateLimit` / `setConnection` | `onlyOwner` (Safe 2/3) | privileged; simulated to revert `OwnableUnauthorizedAccount` from unprivileged caller. |
| `initialize` | `initializer` | already initialized (owner set). |
| `upgradeToAndCall` (UUPS) | `_authorizeUpgrade` `onlyOwner` | privileged. |
| `transferOwnership`/`acceptOwnership`/`renounceOwnership` | Ownable2Step | privileged. |
| views: `getImplementation, connection, rateLimit, hubAssetManager, hubChainId, owner, pendingOwner` | — | read-only. |

## ConnectionV3 (live withdrawal gate) — `0xFA58…`(BNB, unverified≈`0x0287` Arb verified)
| fn | guard | why safe |
|---|---|---|
| `verifyMessage(srcChainId,srcAddr,connSn,payload,sigs)` | requires ≥threshold **distinct validator** ECDSA sigs over the bound hash | the gate. Distinct-signer dedup + `existsInValidators` ⇒ true 2-of-2. `receipts` replay guard set then confirmed by sig (revert rolls it back). msg.sender bound into hash ⇒ can't reuse another dapp's sigs. |
| `sendMessage(dst,dstAddr,payload)` | none (open) | only increments `connSn` and emits `Message`; moves no value. Anyone emitting is harmless (destination still needs 2-of-2). |
| `updateValidators(pubkeys,threshold)` | `onlyOwner` | privileged; instant (O-1). |
| `setValidatorThreshold` | `onlyOwner` | privileged. |
| `withdrawFee()` | `onlyOwner` | privileged (fee sweep). |
| `initialize`,`upgradeToAndCall`,ownership | initializer / onlyOwner | privileged. |
| views: `listValidators,isValidator,getValidatorThreshold,getReceipt,chainId,connSn,getImplementation,owner` | — | read-only. |

## RateLimit (BNB) — `0x0a15…`
| fn | guard | why safe |
|---|---|---|
| `verifyWithdraw(token,amount)` | `onlyAssetManager` + `whenNotPaused` | only the spoke can call; decrements token bucket; `ratePerSecond==0`⇒no-op (O-3). No value moved. |
| `recvMessage(...sigs)` | `connection.verifyMessage`(2-of-2) + inner `hubAdmin/hubSigner` sig + `executedMessages[deadline]` | sets limits / hubAdmin / hubSigners / pause. Double-gated; forging needs a validator quorum AND a hubAdmin/hubSigner key. |
| `pause(bytes payload)` | inner `hubAdmin/hubSigner` sig only (NO connection) | O-5: DoS only, needs a genuine signed Pause message; unpause is onlyOwner. |
| `pause()` / `unpause()` / `setAssetManager` / `setConnection` | `onlyOwner` | privileged (owner = EOA `0x6be3`, pendingOwner=Safe). |
| `initialize`,`upgradeToAndCall`,ownership | initializer/onlyOwner | privileged. |
| views: `tokenConfigs,executedMessages,getAvailable,getHubSigners,hubAdmin,connection,assetManager,hubManager,hubChainId,paused,getImplementation` | — | read-only. |

## Hub AssetManager — `0xe71a…`
| fn | guard | why safe |
|---|---|---|
| `recvMessage(...,sigs)` (Connection) | `relayMode==Connection` + `connection.verifyMessage`(2-of-2) + `srcAddr==spokeAssetManager[src]` | mints hub token to payload recipient; bound to a 2-of-2 message. |
| `recvMessage(...,depositId)` (MPC) | `onlyMpcCaller` + `relayMode==MPC` + `processedDeposits[depositId]` | O-2: off-chain-authorised mint, scoped to MPC chains. |
| `transfer(token,to,amount,data)` payable | none (open) | **burns caller's own** hub token (`burnFrom(msg.sender)`), messages the asset's fixed origin chain. Can't burn what you don't hold; chain-locked. No inflation. |
| `deployAsset(chainID,addr)` | none (open) | creates an `AssetManager`-owned `AssetToken` for a configured chain if none exists. Minter stays AssetManager. Worst case: front-run a not-yet-created asset (empty name); owner can `overrideToken`. No value. |
| `simulateRecvMessage` | always `revert('Simulation completed')` | view-only; no state persists. |
| `setMpcCaller,setRelayMode,configureAssetManager,setAssetImpl,upgradeToken,overrideToken` | `onlyOwner` | privileged. |
| `initialize`,`upgradeToAndCall`,ownership | initializer/onlyOwner | privileged. |
| views: `connection,walletFactory,assetImplementation,spokeAssetManager,assets,assetInfo,relayMode,isMpcCaller,processedDeposits,getImplementation` | — | read-only. |

## Wallet — `0xB4C2…` (one per user via beacon)
| fn | guard | why safe |
|---|---|---|
| `recvMessage(...sigs)` (Connection) | `connection.verifyMessage`(2-of-2) + `this==factory.getWallet(src,srcAddr)` | executes arbitrary calls only under a 2-of-2 message for THIS wallet's owner. |
| `recvMessage(...,messageId)` (MPC) | `onlyMpcCaller` + `relayMode==MPC` + wallet-identity + `processedMessages` | O-2; scoped to MPC chains ⇒ cannot drive BNB/Arb/Base user wallets. |
| `assetManagerHook(token,from,to,amount,data)` | `onlyAssetManager` | only the AssetManager (inside a verified deposit) triggers it; runs the depositor's own `data`. |
| `executeCalls(bytes)` | `msg.sender==address(this)` | self-only; reachable solely via the guarded entries above. |
| `revertStored(callHash)` | requires `storedCalls[callHash]`; refunds `transfer.from` | O-6: permissionless cancel; refund to origin; per-wallet storage ⇒ no cross-user. |
| `executeStored(calls)` | requires `storedCalls[keccak(calls)]` | executes a pre-committed call set (depositor chose the hash); trigger-only, cannot alter. |
| `simulateRecvMessage` | always reverts | view-only. |
| views: `factory,connection,assetManager,storedCalls,transferStructs,processedMessages` | — | read-only. |

## WalletFactory — `0x0b45…`
| fn | guard | why safe |
|---|---|---|
| `getWallet(chainId,user)` | none (open) | deterministically deploys the (chainId,user) wallet; anyone pre-deploying yields the same address, empty wallet. No value. |
| `deploy(salt)` | `msg.sender==address(this)` | self-only. |
| `updateWalletImplementation` | `onlyOwner` | privileged — **beacon; changes ALL wallets' code** (high-power, Safe-held). |
| `initialize`,`upgradeToAndCall`,ownership | initializer/onlyOwner | privileged. |
| views: `implementation,getDeployedAddress,getImplementation` | — | read-only. |

## AssetToken — `0xaEcB…` (behind each hub-asset proxy)
| fn | guard | why safe |
|---|---|---|
| `mintTo` / `burnFrom` | `onlyOwner` (= AssetManager) | only the AssetManager mints/burns (invariant 2). |
| `transfer/transferFrom/approve` (ERC20) | standard | moves only caller's own tokens. |
| `initialize`,`upgradeToAndCall`,ownership | initializer/onlyOwner | privileged. |

## VaultToken — `0xBA52…`
| fn | guard | why safe |
|---|---|---|
| `deposit(token,amount)` | `isSupported`+`maxDeposit`+`amount>0` | mints `translate(amount)` vault tokens for `amount` in ⇒ fully backed (invariant 4). Fees=0. |
| `withdraw(token,amount)` | `isSupported`+`amount>0` | burns `amount`, sends `translate(amount)` out; preserves `(reserves−supply)`. Rounding is down (favours vault). |
| `depositAndBurn(token,amount)` | `isSupported`+`amount>0` | adds backing, mints nothing (donation). Raises backing. |
| `_update` hook | calls `rateLimits.update` (owner-set) | external call to a trusted contract; DoS only if that contract misbehaves. |
| `addSupportedToken/removeSupportedToken/updateToken/setFeeRecipient/setMaxDeposit` | `onlyOwner` | privileged — **cfgDec is set here; O-4 depends on it.** |
| `transfer/transferFrom/approve`,`initialize`,`upgradeToAndCall`,ownership | standard/onlyOwner | own funds / privileged. |
| views: `tokenInfo,supportedTokens,getVaultReserves,getAllTokenInfo,feeRecipient,rateLimits,…` | — | read-only. |

## Router — `0x053d…`
| fn | guard | why safe |
|---|---|---|
| `execute(Call[])` / `executeC(bytes)` payable | `onlyAuthorized` (owner or allowlisted) | arbitrary-call executor, but not reachable by unprivileged callers; allowlist is `onlyOwner`. |
| `addAuthorizedCaller/removeAuthorizedCaller` | `onlyOwner` | privileged; no self-grant. |
| `receive()` | none | accepts ETH; no accounting to corrupt. |
| `initialize`,`upgradeToAndCall`,ownership,views | initializer/onlyOwner | privileged/read-only. |

---
# Artifact B — State-dependency map and compositions examined

## What each function writes → who reads and trusts it
| writer | state written | readers that trust it | attacker-influenceable? |
|---|---|---|---|
| `ConnectionV3.verifyMessage` | `receipts[srcChainId][connSn]=true` | itself (replay guard) next call | no — only set atomically with a valid quorum |
| `ConnectionV3.updateValidators/setThreshold` | `validators[]`, `validatorsThreshold` | every `verifyMessage` on every dapp using this connection | owner-only (Safe) |
| `ConnectionV3.sendMessage` | `connSn++` | off-chain relayer / next message id | anyone may bump it, but the id only labels an event |
| `AssetManager._processMessage` | `AssetToken` supply (mint) | `AssetManager.transfer` (burn), VaultToken, wallets | only via 2-of-2 or MPC caller |
| `AssetManager.transfer` | `AssetToken` supply (burn) + spoke message | spoke `recvMessage` | burns caller's own balance only |
| `AssetManager.deployAsset/overrideToken` | `assets[chain][addr]`, `assetInfo` | `_processMessage` (mint target), `transfer` (burn origin) | `deployAsset` open but yields AssetManager-owned token; `overrideToken` owner-only |
| `AssetManager.setRelayMode/setMpcCaller` | `relayMode`, `isMpcCaller` | both `recvMessage` variants, Wallet MPC path | owner-only |
| `RateLimit.verifyWithdraw` | `tokenConfigs[t].available/lastUpdated` | next `verifyWithdraw` | only spoke calls it; refills by time |
| `RateLimit.recvMessage` | `tokenConfigs`, `hubAdmin`, `hubSigners`, `paused`, `executedMessages[deadline]` | `verifyWithdraw`, `_verifyAndDecodePayload` | 2-of-2 + hubAdmin/hubSigner sig |
| `Wallet.assetManagerHook/executeCalls` | `storedCalls[h]`, `transferStructs[h]` | `revertStored`, `executeStored` | key `h` chosen by depositor, per-wallet only |
| `Wallet.recvMessage(MPC)` | `processedMessages[id]` | itself (replay) | MPC caller only |
| `VaultToken.deposit/withdraw` | vault-token supply, token reserves | `withdraw` payout, `getVaultReserves` | open, but math preserves backing surplus |
| `VaultToken.addSupportedToken` | `tokenInfo[t].decimals` (cfgDec) | `deposit/withdraw` decimals math | **owner-only, and correctness-critical (O-4)** |
| `WalletFactory.updateWalletImplementation` | beacon `implementation` | every Wallet delegatecall | owner-only (system-wide power) |

## Compositions worked (writer-before-reader, single actor, multi-tx, repetition, boundaries)

1. **Deposit → mint → withdraw round-trip (inflation attempt).** `spoke.transfer` (deposit X) →
   2-of-2 → `AssetManager` mints X hub tokens → `AssetManager.transfer` burns X → 2-of-2 →
   `spoke.recvMessage` releases X. Net zero; hub tokens are chain-locked (`assetInfo.chainID`) so
   you cannot burn a BNB-asset to withdraw elsewhere. **No inflation.**

2. **Reentrancy on native withdrawal.** `spoke.recvMessage` releases native last via `call`.
   Re-entering with the same `connSn` reverts (`receipts` already set); a different `connSn` needs
   fresh 2-of-2 sigs; `rateLimit.available` already decremented before the send. **No double-spend.**

3. **Rate-limit split (repetition).** Splitting one authorised withdrawal into N is impossible — a
   2-of-2 message authorises one `(connSn,payload,amount)`; N withdrawals need N messages. Within
   the bucket, N small `verifyWithdraw` calls never exceed `available` (a running balance;
   time-refill only). ERC-20s are uncapped anyway (O-3). **No splitting profit.**

4. **VaultToken cross-asset (deposit-cheap/withdraw-expensive).** Deposit token A, withdraw token B.
   Safe iff every token is $1 and `cfgDec==spokeDec`. Verified: all reachable tokens match and are
   USDT/USDC; fees are 0 so no fee-rounding/splitting edge. Residual: 3 non-EVM/exotic tokens'
   decimals unverifiable (O-4). Backing surplus `(reserves−supply)` is invariant under deposit and
   withdraw (algebra checked). **No confirmed profit; one unresolved config check.**

5. **Vault fee-split / dust rounding (repetition).** `depositFee=withdrawalFee=0` for all tokens ⇒
   nothing to round to zero by splitting; `translateOutgoing` rounds **down** (favours vault), so
   many small withdrawals lose more dust. **No profit.**

6. **Stored-call double-spend (executeStored vs revertStored).** Both consume `storedCalls[h]`
   (delete-before-use), so a stored call resolves exactly once — either executed or refunded, never
   both. Keys are per-wallet and per depositor-chosen `data`; cross-wallet/cross-user collision is
   impossible (separate contract storage). Reusing the same `data` in one wallet orphans the second
   mint (self-loss), not others' funds. **No double-spend, no cross-user theft.**

7. **Drive a victim's hub wallet.** Wallet execution needs `this==factory.getWallet(src,srcAddr)`.
   Connection path: needs 2-of-2 over a message whose `from` equals the real spoke depositor
   (`from = msg.sender.toBytes()` on the spoke) — cannot be forged. MPC path: `relayMode==MPC`
   restricts to MPC-chain wallets. **BNB/Arb/Base user wallets are unreachable by an attacker**
   (reachable only by a compromised MPC caller for MPC chains — O-2).

8. **Cross-connection / cross-chain signature replay.** The signed hash binds `srcChainId`,
   `dstChainId` (receiver connection's own `chainId`), `dappAddr=msg.sender`, `connSn`, payload.
   Different chains have different `chainId` (BNB=4, Arb=23, Base=30, hub=146) and different dapps ⇒
   a signature for one (chain,dapp) fails on another. `receipts` blocks same-`connSn` replay on one
   connection. **No replay.** (Caveat: internal-id aliasing — the same spoke address is registered
   under ids 4/5 and routed as dst=24 — is an off-chain signing concern, not an on-chain bypass,
   because the spoke's own `chainId` is what enters the hash; see §Off-chain.)

9. **RateLimit admin-message replay (deadline key).** `executedMessages[deadline]` is consumed per
   message; a captured payload cannot be reused (deadline burned) and cannot be re-kinded (the inner
   sig covers `kind|deadline|data`). The only oddity is `pause(bytes)` skipping the 2-of-2 (O-5,
   liveness). **No theft.**

10. **deployAsset / overrideToken front-run.** `deployAsset` is open but the created token is
    AssetManager-owned (minter unchanged); `overrideToken`/`upgradeToken` are owner-only. Front-
    running asset creation yields an empty-name token the owner can override. **No value path.**

---
# Off-chain boundary — what the on-chain result does and does not establish

The on-chain audit establishes: signature verification, quorum arithmetic, replay protection,
withdrawal accounting, wallet-identity binding, and chain-locking are **correct as written**, and
no unprivileged caller can move value or seize control through them. It does **not** establish that
the system is safe, because these components decide correctness off-chain:

- **Validators (`0xDcadE7…`, `0x711572…`).** Decide which messages are authentic. On-chain we
  verify *that two distinct validator sigs are present*; we cannot verify the keys are held by
  independent honest parties, are in an HSM/MPC, or that "a deposit happened on the source chain"
  matches what they sign. Both are EOAs that never transact (pure signers). If they sign a
  withdrawal for an event that did not occur, the spoke pays out and nothing on-chain stops it
  (ERC-20s uncapped). This is the whole ballgame for a bridge and is **not** answerable from the
  destination contract.
- **MPC callers / NEAR Chain Signatures (`0x17a2…`, `0x47502d…`).** Decide MPC-chain deposits with
  no on-chain signature. Compromise = mint + wallet-drive for MPC chains. Scoped away from
  BNB/Arb/Base on-chain, so the target is insulated *unless* an MPC-minted asset is made fungible
  with a BNB asset in the money market.
- **Relayer / router labelling.** Chooses delivery and `dstChainId` routing; the internal chain-id
  aliasing (same spoke under ids 4/5, routed as 24) means the off-chain signer must compute the
  hash with the receiving connection's real `chainId`. A signer bug here could authorise a wrong
  destination. On-chain this is bounded (the spoke's own `chainId` enters the hash), but the signer
  correctness is unverifiable from chain.
- **Payload constructor (money-market backend).** Builds the arbitrary `Wallet`/`Router` payloads.
  A signer signing a malicious payload = that wallet executing it. Collapses into the validator
  trust.

Evidence gathered (see `evidence/`, `docs/05_OFFCHAIN_COMPONENTS.md`): 2-of-2 live with 2 validators;
hub `connSn≈201,678` (heavy real use); 17 `BridgeRequest` (MPC) events to Tron/chain-66 only; MPC
callers active (txCount 20). This shows the paths are real and in use; it cannot show the operators
are honest or independent.

# Configuration audit (code-as-configured)
| parameter | live value | coherent? |
|---|---|---|
| Connection threshold / validators | 2 / {0xDcadE7,0x711572} (all chains) | coherent but minimal (2-of-2, single set system-wide) |
| RateLimit native BNB | rate ≈246 BNB/day, cap 102.77 BNB | **cap < balance (340 BNB)** — partial throttle only |
| RateLimit USDT/USDC/ETH/BTCB | `ratePerSecond=0` | **disabled** (O-3) — guard vacuous for ERC-20s |
| relayMode | Connection for 1,2,4,5,6,23,24,30; MPC for 66, Tron | BNB (4) = Connection ⇒ MPC callers cannot touch it |
| VaultToken cfgDec vs spokeDec | equal for all reachable tokens; fees 0 | coherent where verifiable (O-4 residual on exotic chains) |
| VaultToken on-hand reserves / supply | ≈0.90 | reserves partly removed/deployed; **verify solvency** (not a confirmed unprivileged exploit) |
| RateLimit owner | EOA `0x6be3` (pendingOwner=Safe, not accepted) | single-key control of the limiter until accepted |
| Router owner | EOA `0xB67e39` | single hot key owns the solver executor |

# Coverage and assumptions
- **Surface:** all 9 in-scope contracts enumerated mechanically (Artifact A), every external/public
  entry + inherited OZ entries accounted for. **Compositions:** 10 sequences worked (Artifact B),
  including repetition (rate-limit split, vault fee/dust) and boundary (chain-id, deadline, epoch-
  free) cases. Both passes complete.
- **Assumed / could not verify from chain, and how the verdict would change if wrong:**
  1. `ConnectionV3` live BNB impl `0xFA58` is **unverified**; I treated it as the verified Arb/Base
     `ConnectionV3` (99.1% byte-identical, identical selectors, gate confirmed by simulation). If the
     60-byte delta hides a changed `verifyMessage`, O-1's gate could be weaker than analysed —
     **verify or re-derive**. (`recovered/bsc-connection-0xFA58`.)
  2. Non-EVM / chain-26745 VaultToken tokens' `decimals()` unverifiable (O-4). If any exceeds its
     `cfgDec`, that becomes a **confirmed economic drain** of the vault.
  3. Off-chain honesty of validators, MPC callers, relayer, payload builder — assumed; if false, O-1/
     O-2 are live drains. The on-chain code cannot constrain this.
  4. `AssetToken` (`0xaEcB`) and Intents/Solver (`0xA5e0`) impls unverified; AssetToken selectors
     fully match the verified source; the Intents contract was not deep-audited (6 selectors
     unresolved) — it is a money-market sibling, not a bridge dependency.
- **Result:** no confirmed unprivileged on-chain finding. The reportable risk is the off-chain trust
  surface (O-1/O-2), the disabled ERC-20 rate limits (O-3), and the config-dependent vault decimals
  invariant (O-4). Minimal fixes: add a timelock to validator-set changes and per-asset on-chain
  withdrawal caps (O-1/O-3); assert `decimals()==cfgDec` in `addSupportedToken` (O-4); require the
  2-of-2 in `RateLimit.pause(bytes)` or bind it to a chain id (O-5).
