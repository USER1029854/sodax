# Off-chain components in the trust path

These have no bytecode to read and no address to simulate. Each is named with the exact
decision it controls, what breaks if it decides wrongly or is compromised, and the on-chain
evidence that bounds its real behavior.

## OFF-1 — The 2-of-2 validator signers  (`0xDcadE7…b7c1`, `0x711572…38a2`)
- **Decision controlled:** whether a cross-chain message is authentic. `Connection.verifyMessage`
  releases a BNB withdrawal iff ≥2 signatures from this set are present. This is THE gate on
  the target's `recvMessage` (which has no `msg.sender` check).
- **If wrong/compromised:** anyone holding both keys can forge a withdrawal message and drain the
  BNB spoke up to the (mostly absent) rate limits — no other on-chain check stands in the way.
  The same two keys gate **every** Connection on BNB, Arbitrum, Base and the Sonic hub, so a
  single 2-key compromise is a system-wide drain.
- **On-chain evidence of real behavior:**
  - Both addresses are EOAs that have **never sent a transaction** (`txCount=0`) → they are
    pure signing keys; a separate relayer submits the on-chain `recvMessage`/`verifyMessage`
    calls. Consistent with an MPC/threshold-signing setup where the signer never holds gas.
  - Live threshold=2, validator count=2 (a true 2-of-2 — no margin; losing one key halts the
    bridge, compromising both drains it).
  - BNB `Connection.connSn`=28,460 and Sonic hub `Connection.connSn`≈201,678 with 280 Message
    events in the last 40k Sonic blocks → the signer set is actively authorizing high message
    volume right now.
- **Who runs them:** not determinable on-chain. The design doc strings ("NEAR Chain Signatures")
  and the txCount=0 property are consistent with the validators being **NEAR MPC-derived keys**
  operated by the SODAX backend, but this is inference, not proof. → `04_UNRESOLVED.md`.

## OFF-2 — NEAR Chain-Signatures MPC + the MPC relay callers (`0x17a2…168D`, `0x47502d…d984`)
- **Decision controlled:** for chains in `RelayMode.MPC`, `HubAssetManager.recvMessage(...,bytes32
  depositId,...)` mints hub AssetTokens **with no signature verification at all** — it trusts
  `isMpcCaller` entirely. The `Wallet` MPC path is the same. `IAssetManager` docs name this the
  "NEAR Chain Signatures path".
- **If wrong/compromised:** either MPC-caller EOA can mint arbitrary hub AssetTokens for MPC-mode
  chains. Those hub assets are fungible in the money market and 1:1 convertible toward spoke
  withdrawals, so a bad mint is convertible into real spoke asset loss (bounded by per-token
  rate limits — which are zero/absent for the BNB ERC-20s).
- **Scope right now:** MPC mode is enabled **only** for internal chains **66** and **728126428
  (Tron)** — the BNB/Arb/Base spokes are Connection-mode, so the MPC callers cannot *directly*
  credit a BNB deposit. The exposure to BNB is indirect (via the shared money-market asset pool).
- **On-chain evidence:** both callers are EOAs with `txCount=20`, actively submitting; **17
  `BridgeRequest` events**, all to Tron (728126428) and chain 66, payloadLen=82
  (`evidence/tx-samples/hub_relay_evidence.json`). So the NEAR/MPC path is live and used, but
  only for those two chains.

## OFF-3 — The relayer backend (message transport)
- **Decision controlled:** which emitted `Message` / `BridgeRequest` events get delivered, when,
  and with what `dstChainId` routing. `Connection.sendMessage` is permissionless and only emits
  an event; a backend watches events, collects validator signatures, and submits the destination
  `recvMessage`. The relayer cannot forge (the 2-of-2 signature is still required) but it decides
  **liveness** and **ordering**, and it chooses the `dstChainId` label.
- **If wrong/compromised:** censorship / delay of withdrawals; potential griefing via replay
  attempts (blocked on-chain by `receipts[srcChainId][connSn]` and `processedDeposits`).
- **Evidence / nuance:** hub outbound Messages to the `0x348B` spoke are tagged **dstChainId=24**,
  while that spoke's own `Connection.chainId()`=4 (BNB). `verifyMessage` binds the hash to the
  **receiving connection's own `chainId`**, so the emitted dstChainId is a routing hint the
  relayer/signer must translate correctly. The same spoke address appears under internal ids
  4, 5 and 24 — see the flag in `03_CONFIG_STATE.md` / `04_UNRESOLVED.md`.

## OFF-4 — The hub chain (Sonic) as a trusted state machine
- **Decision controlled:** the entire withdrawal-authorization basis. A hub→BNB withdrawal is a
  message asserting "this hub AssetToken was burned / this account is entitled". The BNB spoke
  never re-checks Sonic state; it trusts that the validators only sign messages reflecting real
  Sonic events.
- **If wrong/compromised:** a Sonic reorg/halt, or a hub-side bug that lets someone mint/burn hub
  AssetTokens improperly, becomes a BNB drain once the validators sign the resulting withdrawal.
  For a bridge, "does the destination's notion of a deposit match what really happened on the
  source?" is the whole game — here it is answered entirely by OFF-1/OFF-2, never by the target
  contract's code.

## OFF-5 — The payload constructor (money-market app backend)
- **Decision controlled:** the arbitrary `ContractCall[]` payloads that `Wallet.executeCalls`
  runs (supply/borrow/swap in the money market). The `Wallet` executes whatever the (2-of-2 or
  MPC) signed message contains against any Sonic contract.
- **If wrong/compromised:** the signer signing a malicious payload = the user's hub wallet
  executing arbitrary calls (drain of that wallet / money-market positions). Collapses into OFF-1.

## OFF-6 — RateLimit hub admin / hub signer (`hubAdmin 0x6be3…`, `hubSigners [0x8fef11…]`)
- **Decision controlled:** the BNB `RateLimit` accepts cross-chain admin messages (set limits,
  change hubAdmin/hubSigners, pause) signed by these off-chain identities. `pause(bytes)` needs
  only a hubAdmin/hubSigner signature — not even the connection 2-of-2.
- **If wrong/compromised:** can zero-out or lift rate limits, or pause withdrawals (griefing).
  `0x8fef11…` is an EOA (`txCount=18`); `0x6be3…` is the same EOA that owns the RateLimit.
