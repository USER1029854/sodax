# Recovered Behavior — unverified contracts in the value path

Three contracts in the target's blast radius have unverified implementations. Each was recovered
from bytecode + live simulation. Detailed artifacts live under `../recovered/`.

## 7.1 BNB Connection live impl `0xFA5859…F262` — THE withdrawal gate  ★ highest priority
Full artifact: `../recovered/bsc-connection-0xFA58/RECOVERY.md`.

- **What it is:** `ConnectionV3` + one added `withdrawFee()` function. The same source is
  **verified on Arbitrum (`0x0287…`) and Base (`0x6958…`)** — use those as the readable source.
- **Etherscan trap:** BscScan's "Implementation" for proxy `0xA143` points at the **stale, older**
  `0x88f0` `ConnectionV3` (no `withdrawFee`). The live EIP-1967 slot is `0xFA58` and it is not
  verified. Reading `0x88f0` and assuming it is live is the mistake to avoid.
- **Recovered function set:** 19 external selectors = ConnectionV3's set + `withdrawFee()`
  (`0xe941fa78`). `verifyMessage` selector `0xdcbfdcfc` unchanged.
- **Empirical proof from an unprivileged caller** (`eth_call`, live state,
  `../evidence/simulations/bsc_connection_spoke.json`):
  - `verifyMessage` with empty sigs → revert `"Not enough signatures passed"`.
  - `verifyMessage` with garbage sigs → revert `"Invalid signature 'v' value"`.
  - the same call routed through the target `SpokeAssetManager.recvMessage` → same reverts.
  - `updateValidators`, `setValidatorThreshold`, `withdrawFee`, `upgradeToAndCall` → all
    `OwnableUnauthorizedAccount` (owner-only).
  - `sendMessage` → succeeds (permissionless emit).
- **Verdict:** behaves as ConnectionV3 (validator-signature gate + owner-only admin) + owner-only
  fee withdrawal. The withdrawal gate holds against unprivileged callers. Residual: exact bytes of
  the 60-byte delta vs the verified Arb copy not line-mapped.

## 7.2 Hub AssetToken impl `0xaEcB…0F07`
Full artifact: `../recovered/sonic-assettoken-0xaEcB/RECOVERY.md`.
- Shared implementation behind every hub AssetToken proxy (e.g. hub-BNB-USDT `0x627c…`).
- Selector set is a complete match to the **verified** `AssetToken.sol` in the HubAssetManager
  bundle. `mintTo`/`burnFrom` are `onlyOwner`; owner = the HubAssetManager, so it is the sole
  minter/burner. `decimals()`=0. Treat the in-bundle `AssetToken.sol` as the source.

## 7.3 Intents/Solver impl `0xA5e0…FbE0` (behind `0x6382D6…`)
Full artifact: `../recovered/sonic-intent-0x6382D6/RECOVERY.md`.
- ERC1967 proxy, unverified impl, owner = Safe `0x36BB`. Selectors resolve to an Ownable2Step+UUPS
  contract wired to the same `assetManager` + `walletFactory`, with `intentStates(bytes32)` →
  intent/solver settlement. 6 selectors remain unresolved. It holds hub AssetTokens (in the
  money-market blast radius) but is **not** referenced by the bridge code paths. Partially
  unresolved — see `04_UNRESOLVED.md`.
