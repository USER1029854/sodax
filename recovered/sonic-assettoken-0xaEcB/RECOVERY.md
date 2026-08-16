# Recovered behavior — Hub `AssetToken` implementation `0xaEcBEE3F1e3dFdF819357A4537dA8d00f4140F07` (Sonic)

**Role:** the shared UUPS implementation behind every hub "AssetToken" ERC1967 proxy (e.g. hub-BNB-USDT `0x627c…Cce6`). Each hub AssetToken is the mint/burn representation of a spoke asset; `HubAssetManager` mints on deposit and burns on withdrawal. **UNVERIFIED** on the Sonic explorer.

**Recovery:** dispatcher-parsed selectors are a complete match to the **verified** `AssetToken.sol` shipped inside the HubAssetManager source bundle (`contracts/sonic/HubAssetManager-impl_0xe71a/contracts/assetManager/AssetToken.sol`):
```
mintTo(address,uint256)  burnFrom(address,uint256)  decimals()  name() symbol() totalSupply()
balanceOf(address) transfer(address,uint256) approve(address,uint256) transferFrom(...) allowance(...)
owner() transferOwnership(address) renounceOwnership() upgradeToAndCall(address,bytes)
proxiableUUID() getImplementation() initialize(string,string)
```
No unexpected selectors. `mintTo`/`burnFrom` are `onlyOwner`; the owner of each proxy is the `HubAssetManager` (set at `deployAsset` time), so the AssetManager is the sole minter/burner. `decimals()` returns 0. Behavior is that of the verified `AssetToken.sol`; treat that file as the readable source.
