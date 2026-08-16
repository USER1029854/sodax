# Integrity Checks — are the shared building blocks what they claim to be?

Checked against **real upstream**, not against the copy shipped with the project.

## 1. OpenZeppelin 5.1.0 — byte-identical to upstream npm ✓
Upstream fetched from `registry.npmjs.org` (`@openzeppelin/contracts@5.1.0`,
`@openzeppelin/contracts-upgradeable@5.1.0`) and `diff`ed against the live verified bundles:

| file | result |
|---|---|
| `proxy/utils/UUPSUpgradeable.sol` | **IDENTICAL** |
| `access/OwnableUpgradeable.sol` | **IDENTICAL** |
| `access/Ownable2StepUpgradeable.sol` | **IDENTICAL** |
| `proxy/ERC1967/ERC1967Utils.sol` | **IDENTICAL** |
| `proxy/ERC1967/ERC1967Proxy.sol` | **IDENTICAL** |
| `token/ERC20/utils/SafeERC20.sol` | **IDENTICAL** |

The upgrade machinery and the proxy that fronts the target are stock OZ — a diff-based review of
the app logic is not blinded by a tampered baseline. Internally, the same OZ files are identical
across 12–16 independent deployment bundles; the only version drift is in the **stale** cached
ConnectionV3 `0x88f0` (older OZ), which is not the live code.

## 2. Gnosis Safe — canonical SafeL2 1.4.1 ✓
The owner Safe `0x36BB…` uses singleton `0x29fcB43b46531BcA003ddC8FCB67FFE91900C762` and fallback
handler `0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99`. Runtime bytecode of both is **byte-identical
between BNB and Ethereum mainnet** (the canonical Safe 1.4.1 deployment addresses):

| component | size | BNB == ETH mainnet |
|---|---|---|
| SafeL2 singleton | 24,421 B | **yes (sha 1:1)** |
| CompatibilityFallbackHandler | 5,637 B | **yes (sha 1:1)** |

Not a vanity/forked Safe.

## 3. SpokeAssetManager logic — consistent across the three spokes ✓
- `SpokeAssetManager.sol` source is **identical** between BNB and Arbitrum (`diff -q` clean).
- Runtime bytecode (metadata stripped, 10,057 B) is **byte-identical between BNB `0x79f9` and Base
  `0x79F9`**; Arbitrum `0x6BC8` is the same length and same source (metadata-only difference).
- All three spokes therefore run the same audited logic; the target is not a one-off variant.

## 4. ConnectionV3 (withdrawFee) — same source across BNB(live)/Arb/Base ✓ (with a caveat)
Metadata-stripped runtime is the same length (6,779 B) on BNB live `0xFA58`, Arb `0x0287`
(verified) and Base `0x6958` (verified); BNB-vs-Arb differ in only 60/6779 bytes. See
`07_RECOVERED_BEHAVIOR.md`. Caveat: the BNB copy is **unverified** and the 60-byte delta was not
mapped to source lines; behavior was instead confirmed by simulation.

## 5. Third-party libs present in-bundle
- `solmate/utils/CREATE3.sol` (WalletFactory) — deterministic wallet deployment. Present as source;
  not diffed against upstream solmate (recommended as a follow-up).
- RLP (`RLPEncode.sol`/`RLPReader.sol`) and `AddressLib`/`TransferLib` are project code, in-bundle.

## Hygiene note (not a vulnerability)
`WalletFactory.sol` ships a production `import {console} from 'forge-std/console.sol';` (a leftover
debug import). Harmless at runtime but indicates test scaffolding reached the deployed source.

## Recommended residual integrity checks (not completed here)
- Byte-diff `solmate/CREATE3.sol` and the RLP libraries against their upstream releases.
- Map the 60-byte delta of BNB `0xFA58` vs verified Arb `0x0287` to source (or obtain verification).
