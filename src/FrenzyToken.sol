// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title Frenzy by TokenWorks (FRENZY)
/// @notice A fixed-supply ERC-20. The whole supply is minted once, in the constructor, to whoever deploys
/// the contract. Nothing can mint more, and the contract has no owner, pause, blacklist, fee or hook.
/// @dev The Solidity name is `FrenzyToken`; the token's own name and symbol are what `name()` and
/// `symbol()` return. The constructor takes no arguments and calls no other contract.
contract FrenzyToken is ERC20 {
    /// @notice The whole supply: 1,000,000,000 FRENZY at 18 decimals.
    uint256 public constant INITIAL_SUPPLY = 1_000_000_000 * 10 ** 18;

    /// @notice The token's image as the requester published it, by IPFS content id. Informational only:
    /// nothing on chain reads it and nothing can change it.
    string public constant IMAGE_URI = "ipfs://bafybeih353f2tznzddfpg6adj5xq3walyvsqmgy2d42zj3vtodlaboyvzq";

    /// @notice Mints `INITIAL_SUPPLY` to the deployer (`msg.sender`), once.
    constructor() ERC20("Frenzy by TokenWorks", "FRENZY") {
        _mint(msg.sender, INITIAL_SUPPLY);
    }
}
