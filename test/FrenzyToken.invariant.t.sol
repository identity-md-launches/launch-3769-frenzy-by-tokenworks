// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {FrenzyToken} from "../src/FrenzyToken.sol";

/// @notice Drives transfers, approvals and pulls between a fixed set of holders, valid and invalid alike.
contract FrenzyHandler is Test {
    FrenzyToken public immutable token;
    address[] public actors;
    uint256 public calls;
    /// @dev Counted rather than asserted here: a revert inside a handler is discarded by the fuzzer.
    uint256 public violations;

    constructor(FrenzyToken token_, address[] memory actors_) {
        token = token_;
        actors = actors_;
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function transfer(uint256 fromSeed, uint256 toSeed, uint256 amount) external {
        address from = actors[fromSeed % actors.length];
        address to = actors[toSeed % actors.length];
        // One time in four the amount is left unbounded, so failing transfers are exercised too.
        if (amount % 4 != 0) amount = bound(amount, 0, token.balanceOf(from));
        calls++;
        uint256 balance = token.balanceOf(from);
        vm.prank(from);
        try token.transfer(to, amount) {
            if (amount > balance) violations++;
        } catch {
            if (amount <= balance) violations++;
        }
    }

    function approve(uint256 ownerSeed, uint256 spenderSeed, uint256 amount) external {
        address owner = actors[ownerSeed % actors.length];
        address spender = actors[spenderSeed % actors.length];
        calls++;
        vm.prank(owner);
        token.approve(spender, amount);
    }

    function transferFrom(uint256 spenderSeed, uint256 fromSeed, uint256 toSeed, uint256 amount) external {
        address spender = actors[spenderSeed % actors.length];
        address from = actors[fromSeed % actors.length];
        address to = actors[toSeed % actors.length];
        if (amount % 4 != 0) amount = bound(amount, 0, token.balanceOf(from));
        calls++;
        uint256 allowed = token.allowance(from, spender);
        uint256 balance = token.balanceOf(from);
        vm.prank(spender);
        try token.transferFrom(from, to, amount) {
            // A pull went through without the allowance or the balance to cover it.
            if (amount > allowed || amount > balance) violations++;
        } catch {
            // A pull that was fully covered reverted.
            if (amount <= allowed && amount <= balance) violations++;
        }
    }
}

contract FrenzyTokenInvariantTest is Test {
    uint256 constant SUPPLY = 1_000_000_000e18;

    FrenzyToken token;
    FrenzyHandler handler;
    address[] actors;

    function setUp() public {
        token = new FrenzyToken();
        for (uint256 i = 0; i < 6; i++) {
            actors.push(address(uint160(0xF00D0000 + i)));
        }
        handler = new FrenzyHandler(token, actors);
        // The deployer holds everything at first; hand it to the first holder so the handler owns the flows.
        token.transfer(actors[0], SUPPLY);
        targetContract(address(handler));
    }

    function invariant_supplyNeverChanges() public view {
        assertEq(token.totalSupply(), SUPPLY);
        assertEq(token.totalSupply(), token.INITIAL_SUPPLY());
    }

    function invariant_transfersSucceedExactlyWhenCovered() public view {
        assertEq(handler.violations(), 0, "a transfer or pull succeeded uncovered, or reverted covered");
    }

    function invariant_balancesSumToTheSupply() public view {
        uint256 sum;
        for (uint256 i = 0; i < actors.length; i++) {
            sum += token.balanceOf(actors[i]);
        }
        assertEq(sum, SUPPLY, "tokens appeared or vanished");
        assertEq(token.balanceOf(address(token)), 0);
        assertEq(token.balanceOf(address(handler)), 0);
        assertEq(token.balanceOf(address(this)), 0);
    }
}
