// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {FrenzyToken} from "../src/FrenzyToken.sol";

/// @notice Drives transfers, approvals and pulls among several holders and keeps its own ledger of
/// every balance and allowance. Any difference between the ledger and the token is counted.
contract FrenzyGhostHandler is Test {
    FrenzyToken public immutable token;
    address[] public actors;

    mapping(address => uint256) public ghostBalance;
    mapping(address => mapping(address => uint256)) public ghostAllowance;

    uint256 public mismatches;
    uint256 public successfulMoves;
    uint256 public totalMoved;

    constructor(FrenzyToken token_, address[] memory actors_, address holder) {
        token = token_;
        actors = actors_;
        ghostBalance[holder] = token_.balanceOf(holder);
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function transfer(uint256 fromSeed, uint256 toSeed, uint256 amount) external {
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        uint256 balance = ghostBalance[from];
        if (amount % 5 != 0) amount = bound(amount, 0, balance);
        vm.prank(from);
        try token.transfer(to, amount) returns (bool ok) {
            if (!ok || amount > balance) {
                mismatches++;
                return;
            }
            ghostBalance[from] -= amount;
            ghostBalance[to] += amount;
            successfulMoves++;
            totalMoved += amount;
        } catch {
            if (amount <= balance) mismatches++;
        }
    }

    function approve(uint256 ownerSeed, uint256 spenderSeed, uint256 amount, bool infinite) external {
        address owner = _actor(ownerSeed);
        address spender = _actor(spenderSeed);
        if (infinite) amount = type(uint256).max;
        vm.prank(owner);
        try token.approve(spender, amount) returns (bool ok) {
            if (!ok) mismatches++;
            ghostAllowance[owner][spender] = amount;
        } catch {
            mismatches++;
        }
    }

    function transferFrom(uint256 spenderSeed, uint256 fromSeed, uint256 toSeed, uint256 amount) external {
        address spender = _actor(spenderSeed);
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        uint256 allowed = ghostAllowance[from][spender];
        uint256 balance = ghostBalance[from];
        if (amount % 5 != 0) amount = bound(amount, 0, allowed < balance ? allowed : balance);
        vm.prank(spender);
        try token.transferFrom(from, to, amount) returns (bool ok) {
            if (!ok || amount > allowed || amount > balance) {
                mismatches++;
                return;
            }
            if (allowed != type(uint256).max) ghostAllowance[from][spender] = allowed - amount;
            ghostBalance[from] -= amount;
            ghostBalance[to] += amount;
            successfulMoves++;
            totalMoved += amount;
        } catch {
            if (amount <= allowed && amount <= balance) mismatches++;
        }
    }

    /// @dev Strangers probing for a mint, burn or admin path: every one must fail and change nothing.
    function probeAdmin(uint256 callerSeed, uint256 sigSeed, uint256 amount) external {
        address caller = _actor(callerSeed);
        string[6] memory sigs = [
            "mint(address,uint256)",
            "burn(address,uint256)",
            "burnFrom(address,uint256)",
            "transferOwnership(address,uint256)",
            "seize(address,uint256)",
            "freeze(address,uint256)"
        ];
        vm.prank(caller);
        (bool ok,) = address(token).call(abi.encodeWithSignature(sigs[sigSeed % sigs.length], caller, amount));
        if (ok) mismatches++;
    }
}

contract FrenzyTokenGhostInvariantTest is Test {
    uint256 constant SUPPLY = 1_000_000_000e18;

    FrenzyToken token;
    FrenzyGhostHandler handler;
    address[] actors;

    function setUp() public {
        address deployer = address(0xD3910);
        vm.prank(deployer);
        token = new FrenzyToken();
        actors.push(deployer);
        for (uint256 i = 1; i < 5; i++) {
            actors.push(address(uint160(0xBEEF0000 + i)));
        }
        handler = new FrenzyGhostHandler(token, actors, deployer);
        targetContract(address(handler));
    }

    /// forge-config: default.invariant.runs = 128
    function invariant_ledgerMatchesToken() public view {
        assertEq(handler.mismatches(), 0, "a call succeeded or failed against the ledger");
        for (uint256 i = 0; i < actors.length; i++) {
            assertEq(token.balanceOf(actors[i]), handler.ghostBalance(actors[i]), "balance drifted");
            for (uint256 j = 0; j < actors.length; j++) {
                assertEq(
                    token.allowance(actors[i], actors[j]),
                    handler.ghostAllowance(actors[i], actors[j]),
                    "allowance drifted"
                );
            }
        }
    }

    /// forge-config: default.invariant.runs = 128
    function invariant_supplyFixedAndFullyHeld() public view {
        assertEq(token.totalSupply(), SUPPLY);
        uint256 sum;
        for (uint256 i = 0; i < actors.length; i++) {
            sum += token.balanceOf(actors[i]);
        }
        assertEq(sum, SUPPLY, "tokens appeared or vanished");
        assertEq(token.balanceOf(address(0)), 0);
        assertEq(token.balanceOf(address(handler)), 0);
    }

    /// forge-config: default.invariant.runs = 128
    function invariant_noHolderAboveSupply() public view {
        for (uint256 i = 0; i < actors.length; i++) {
            assertLe(token.balanceOf(actors[i]), SUPPLY);
        }
    }
}
