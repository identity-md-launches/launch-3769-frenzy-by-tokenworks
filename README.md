# Frenzy by TokenWorks (FRENZY)

A fixed-supply ERC-20 for the FRENZY launch on Robinhood Chain (chain id 4663).

| | |
| --- | --- |
| Solidity contract | `FrenzyToken` (`src/FrenzyToken.sol`) |
| `name()` | `Frenzy by TokenWorks` |
| `symbol()` | `FRENZY` |
| `decimals()` | `18` |
| Total supply | 1,000,000,000 FRENZY = `1000000000000000000000000000` minor units |
| Constructor arguments | none |
| Owner / admin | none |
| Token image | `ipfs://bafybeih353f2tznzddfpg6adj5xq3walyvsqmgy2d42zj3vtodlaboyvzq` |

## What the contract does

- The constructor mints the whole supply, once, to the deployer (`msg.sender`). In the launch the deployer
  is the launch factory, which pays all of it out.
- After construction the supply can never change. There is no mint and no burn function. A transfer to the
  zero address reverts rather than burning.
- Transfers move exactly the amount sent: no fee, tax, burn, reflection, limit, cooldown or hook, and no
  address is treated differently from any other. The factory, the pool manager and the distributor
  therefore need no exemption, and the contract does not reference them.
- There is no owner, pause, blacklist, freeze, seizure, upgrade path or proxy. Nobody can move or freeze a
  holder's balance except the holder, or a spender the holder approved.
- The ERC-20 logic is OpenZeppelin Contracts v5.1.0 `ERC20`, unmodified. `FrenzyToken` adds two constants
  and the constructor.

### Named constants

| Constant | Value | Why |
| --- | --- | --- |
| `INITIAL_SUPPLY` | `1_000_000_000 * 10 ** 18` | The supply the brief asks for. |
| `IMAGE_URI` | `ipfs://bafybeih353f2tznzddfpg6adj5xq3walyvsqmgy2d42zj3vtodlaboyvzq` | The brief's token image, by content id. Informational: nothing on chain reads it and it cannot be changed. |

The brief gives the image as
`https://emerald-cheerful-otter-887.mypinata.cloud/ipfs/bafybeih353f2tznzddfpg6adj5xq3walyvsqmgy2d42zj3vtodlaboyvzq`.
The contract stores the content id from that link rather than the gateway host, so the pointer does not
depend on one gateway staying up. When this project was built the link answered with a PNG image.

## Assumptions

- "The deployer" in the brief is the address that creates the contract, `msg.sender`. Under this launch
  that is the factory, not the wallet that started the transaction; `tx.origin` is never read.
- "FRENZY" is a plain token. The brief names no transfer rule, fee, burn, vesting or governance, so none
  was added. No fee, tax or royalty rate was chosen on the requester's behalf.
- The brief leaves no numeric value open: name, symbol, supply and decimals are all given.
- No permit (EIP-2612), votes or burn extension is included, because the brief does not ask for them.
- The EVM target is `cancun`, solc 0.8.26's default. The launch chain runs Uniswap v4, which needs Cancun.

## Deployment parameters

The project is built to be launched as a custom token. IMD's deployer performs the launch through its
factory once the work is accepted; nothing in this repository deploys, broadcasts or signs. The manifest
(`launch.json`) is written by the launch's manifest step and is deliberately not part of this repository.
The values below are the ones this project fixes or was given for that step.

| Parameter | Value |
| --- | --- |
| Chain | Robinhood Chain, chain id 4663 |
| `token.contract` | `FrenzyToken` |
| `token.name` | `Frenzy by TokenWorks` |
| `token.symbol` | `FRENZY` |
| `token.decimals` | `18` |
| `token.totalSupply` | `1000000000000000000000000000` |
| `token.constructorArgs` | `[]` |
| Application contracts | none |
| Pair | native ETH (`pool.pairedCurrency` is the zero address) |
| `pool.fee` | `12500` (1.25%) |
| `pool.tickSpacing` | `60` |
| `pool.initialPrice` | `79228162514264337593543950336` (the deployer derives the real opening price) |
| `economics.poolBps` | `8000` |
| `economics.initialMarketCapWei` | `10000000000000000000` (10 ETH for the whole supply) |
| `economics.remainderTo` | `0xf59a229dcddb621246998285da1b3c35127ff95f` |

How the supply leaves the factory at launch:

| Share | Amount | Goes to |
| --- | --- | --- |
| 10% | 100,000,000 FRENZY | the launch's MerkleDistributor, for the swarm |
| 80% | 800,000,000 FRENZY | the Uniswap v4 pool, single-sided |
| 10% | 100,000,000 FRENZY | `0xf59a229dcddb621246998285da1b3c35127ff95f` |

Compiler settings, in `foundry.toml`: solc `0.8.26`, optimizer on with 200 runs, `evm_version = "cancun"`,
`bytecode_hash = "none"` so the deployed bytes are reproducible.

## After launch

Nothing. The contract has no setting, no setter and no owner, so there is nothing to configure, hand over
or renounce once it is deployed.

## Operational responsibilities

- **Requester (TokenWorks).** Custody of the 100,000,000 FRENZY sent to
  `0xf59a229dcddb621246998285da1b3c35127ff95f` is the requester's alone; check that the address is one you
  control before the launch is admitted, because the token has no way to recover a transfer. Keep the image
  pinned on IPFS: the contract only records its content id.
- **IMD's deployer.** Deploys through the factory, seeds the pool and funds the distributor. Explorer
  verification of the deployed source is an open item for that step.
- **Nobody.** No one holds a key that can change the token after deployment. This also means mistakes
  cannot be undone: tokens sent to the token contract itself, or to any address without a key, are lost.
  There is no rescue function.
- **Holders and integrators.** `approve` overwrites the previous allowance. As with every ERC-20, changing
  a non-zero allowance to another non-zero value can be front-run by the spender; set it to zero first, or
  approve only what a single action needs. An allowance of `type(uint256).max` is never decremented.

## Security notes

- No external calls, no callbacks to recipients, no `delegatecall`, `selfdestruct`, assembly or libraries
  with external functions, and no ether is accepted.
- Checked against the Slither detectors the verifier rejects on (suicidal, arbitrary-send-erc20,
  unprotected-upgrade, uninitialized-storage, incorrect-shift, encode-packed-collision) by reading the
  code; Slither itself was not run here.
- Passing tests are not a security audit. The token holds no logic beyond OpenZeppelin's audited `ERC20`,
  but an independent review before release is still the launch's own step.

## Build and test

```sh
forge build
forge test
forge fmt --check
```

`test/FrenzyToken.t.sol` covers metadata, the one-time mint to the deployer (including deployment by a
contract through CREATE2), the launch's three payouts arriving whole, successful and failing `transfer`,
`approve` and `transferFrom`, the absence of every mint, burn, owner, pause and blacklist entry point, the
refusal of ether, a walk of the runtime bytecode for forbidden opcodes, and fuzzed conservation of
balances. `test/FrenzyToken.invariant.t.sol` runs random transfers, approvals and pulls between holders and
checks that the supply never changes, that balances always sum to it, and that a transfer succeeds exactly
when balance and allowance cover it.

The tests read no environment variable, use no fork and no `ffi`, and pass in any order.

## Dependencies

Vendored as ordinary files under `lib/` (see `lib/README.md`): forge-std v1.9.7 for tests, and the five
OpenZeppelin Contracts v5.1.0 files the token compiles against.
