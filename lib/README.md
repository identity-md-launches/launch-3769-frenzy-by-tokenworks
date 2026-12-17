# Vendored dependencies

Ordinary files, not git submodules, so the project builds with no network.

| Path | Upstream | Version | Commit | Licence |
| --- | --- | --- | --- | --- |
| `lib/forge-std` | https://github.com/foundry-rs/forge-std | v1.9.7 | `77041d2ce690e692d6e03cc812b57d1ddaa4d505` | MIT or Apache-2.0 |
| `lib/openzeppelin-contracts` | https://github.com/OpenZeppelin/openzeppelin-contracts | v5.1.0 | `69c8def5f222ff96f2b5beff05dfba996368aa79` | MIT |

`lib/forge-std` carries upstream's `src/` unchanged (tests only; nothing from it is deployed).

`lib/openzeppelin-contracts` carries only the five files `FrenzyToken` compiles against, byte for byte
as upstream ships them: `ERC20.sol`, `IERC20.sol`, `extensions/IERC20Metadata.sol`, `utils/Context.sol`
and `interfaces/draft-IERC6093.sol`.
