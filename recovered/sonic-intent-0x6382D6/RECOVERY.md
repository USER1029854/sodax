# Recovered behavior — unverified money-market component `0x6382D6ccD780758C5e8A6123c33ee8F4472F96ef` → impl `0xA5e028eA28E1B4E9538ed6ACf82d6b8C8D64FbE0` (Sonic)

**Discovery:** surfaced as a large receiver of the hub-BNB-USDT AssetToken (`0x627c…Cce6`). ERC1967 proxy; **impl UNVERIFIED**. Owner = Safe `0x36BB…` (2-of-3).

**Recovered selectors (dispatcher parse, resolved via OpenChain where possible):**
```
initialize(address,address,uint256)   HUB_CHAIN_ID()      NATIVE_TOKEN()
assetManager()                         walletFactory()     intentStates(bytes32)
owner() pendingOwner() acceptOwnership() transferOwnership() renounceOwnership()
upgradeToAndCall(address,bytes) proxiableUUID() getImplementation() UPGRADE_INTERFACE_VERSION()
+ 6 unresolved selectors (ca25d319 d3da3330-family, b4db8ed1, c5c03699, 6f02d05f, 016f02e3)
```
**Interpretation:** an **Intents / solver settlement** contract (Ownable2Step + UUPS) wired to the same `assetManager` and `walletFactory` as the bridge. `intentStates(bytes32)` implies per-intent lifecycle tracking. It holds/moves hub AssetTokens that are 1:1 convertible to spoke withdrawals, so it is in the money-market blast radius of the target, but it is **not** referenced by the `SpokeAssetManager` or `HubAssetManager` code paths. Left partially unresolved — see `docs/04_UNRESOLVED.md`. `0xef0Ad93cAdD474751004b513047C09ac35Ad0254` (a `beacon()`-only 379-byte BeaconProxy seen alongside it) is likewise unverified.
