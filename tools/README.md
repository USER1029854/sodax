# Resolution tooling (reproducible)

Python (web3.py) helpers used to build this repo. No Foundry (GitHub release download is blocked
in the build env); Etherscan V2 + public RPC + web3 only.

| file | purpose |
|---|---|
| `esc.py` | Etherscan V2 (`getsourcecode`/`getabi`/`getLogs`) + multi-RPC JSON-RPC + keccak/selector helpers. Chains: bsc, sonic, arbitrum, base, ethereum, … |
| `resolve.py` | classify an address: EOA/contract, verified?, EIP-1967 impl/admin/beacon slots |
| `probe.py` | fetch a contract's ABI (from its impl) and call every zero-arg getter on the live proxy → discovers referenced addresses + live config |
| `fetch_src.py` | fetch verified source and extract it into a compilable tree + `_metadata.json` |
| `simulate.py` | `eth_call` a state-changing function **from an arbitrary unprivileged address** and decode the revert/return (this is how the unverified gate was verified empirically) |
| `safe.py` | resolve a Gnosis Safe: singleton, owners, threshold, guard, modules, fallback handler |

Notes:
- Proxies are resolved by reading the live EIP-1967 slot `0x360894…382bbc`, never trusting the
  explorer's cached "Implementation" field (which was stale for the BNB Connection).
- Etherscan V2 free tier serves the `contract` module on BNB but **not** `account`/`logs`; Sonic
  serves logs. Public BNB archive is pruned.
- API keys are not committed; pass them via the environment if re-running.
