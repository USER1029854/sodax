# Base spoke implementation is shared with BNB

The Base `SpokeAssetManager` proxy `0x348BE4…7Bc3` delegates to implementation
`0x79F9B344bB64aF1E89B0C3d20ded4f299F4ff262` — the **same address and byte-identical runtime**
(metadata-stripped) as the BNB implementation. The source is saved once at:

`../bsc/SpokeAssetManager-impl_0x79f9/`

(Verified via cross-chain runtime bytecode comparison — see `../../docs/06_INTEGRITY_CHECKS.md` §3.)
Arbitrum uses a different implementation address (`0x6BC8…079B`) with identical source, saved
separately at `../arbitrum/SpokeAssetManager-impl_0x6BC8/`.
