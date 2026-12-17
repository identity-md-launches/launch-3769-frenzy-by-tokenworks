// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test, Vm} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {FrenzyToken} from "../src/FrenzyToken.sol";
import {WalletGas} from "./WalletGas.sol";

/// @notice Edge inputs the main suite does not pin: the zero address as a sender or owner, zero-value
/// pulls, allowances at the boundary, self-pulls, and every user-sent function at a wallet's gas.
contract FrenzyTokenEdgeTest is WalletGas {
    uint256 constant SUPPLY = 1_000_000_000e18;

    FrenzyToken token;

    address constant DEPLOYER = address(0xD3910);
    address constant ALICE = address(0xA11CE);
    address constant BOB = address(0xB0B);

    function setUp() public {
        vm.prank(DEPLOYER);
        token = new FrenzyToken();
    }

    // ---------------------------------------------------------------- zero address

    /// @dev Nobody can pull "from" the zero address: there is no allowance from it, and even a
    /// zero-value pull that passes the allowance check is refused when the spent allowance is written
    /// back for the zero-address owner.
    function test_revert_transferFromZeroAddressSender() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, ALICE, 0, 1));
        vm.prank(ALICE);
        token.transferFrom(address(0), BOB, 1);

        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidApprover.selector, address(0)));
        vm.prank(ALICE);
        token.transferFrom(address(0), BOB, 0);
        assertEq(token.totalSupply(), SUPPLY);
    }

    /// @dev A call whose sender is the zero address cannot approve or transfer: no mint path is hidden
    /// behind a zero-address caller.
    function test_revert_zeroAddressCallerCannotTransferOrApprove() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSender.selector, address(0)));
        vm.prank(address(0));
        token.transfer(ALICE, 0);

        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidApprover.selector, address(0)));
        vm.prank(address(0));
        token.approve(ALICE, 1);
        assertEq(token.balanceOf(ALICE), 0);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_revert_zeroTransferToZeroAddressStillRefused() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(DEPLOYER);
        token.transfer(address(0), 0);
    }

    // ---------------------------------------------------------------- allowance boundaries

    function test_zeroValuePullNeedsNoAllowanceAndMovesNothing() public {
        vm.prank(ALICE);
        assertTrue(token.transferFrom(DEPLOYER, BOB, 0));
        assertEq(token.balanceOf(BOB), 0);
        assertEq(token.balanceOf(DEPLOYER), SUPPLY);
        assertEq(token.allowance(DEPLOYER, ALICE), 0);
    }

    function test_pullOfExactlyTheAllowanceLeavesZero() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, 10e18);
        vm.prank(ALICE);
        assertTrue(token.transferFrom(DEPLOYER, BOB, 10e18));
        assertEq(token.allowance(DEPLOYER, ALICE), 0);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, ALICE, 0, 1));
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, BOB, 1);
    }

    /// @dev `type(uint256).max - 1` is a finite allowance and must be spent; only the maximum is infinite.
    function test_allowanceOneBelowMaxIsSpent() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, type(uint256).max - 1);
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, BOB, 1);
        assertEq(token.allowance(DEPLOYER, ALICE), type(uint256).max - 2);
    }

    function test_approveToZeroRevokes() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, 10e18);
        vm.prank(DEPLOYER);
        token.approve(ALICE, 0);
        assertEq(token.allowance(DEPLOYER, ALICE), 0);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, ALICE, 0, 1));
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, ALICE, 1);
    }

    /// @dev Holding tokens does not let a holder pull its own balance through `transferFrom` without
    /// approving itself first.
    function test_revert_selfPullWithoutSelfAllowance() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, DEPLOYER, 0, 1));
        vm.prank(DEPLOYER);
        token.transferFrom(DEPLOYER, BOB, 1);

        vm.prank(DEPLOYER);
        token.approve(DEPLOYER, 1);
        vm.prank(DEPLOYER);
        assertTrue(token.transferFrom(DEPLOYER, BOB, 1));
        assertEq(token.allowance(DEPLOYER, DEPLOYER), 0);
    }

    /// @dev Allowances are per owner and per spender: one approval cannot be used by another spender
    /// or against another owner.
    function test_revert_allowanceIsNotSharedAcrossSpendersOrOwners() public {
        vm.prank(DEPLOYER);
        token.transfer(ALICE, 100e18);
        vm.prank(DEPLOYER);
        token.approve(BOB, 50e18);

        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, ALICE, 0, 1));
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, ALICE, 1);

        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 0, 1));
        vm.prank(BOB);
        token.transferFrom(ALICE, BOB, 1);
    }

    /// @dev A spender with infinite allowance still cannot pull more than the owner holds.
    function test_revert_infiniteAllowanceIsCappedByBalance() public {
        vm.prank(DEPLOYER);
        token.transfer(ALICE, 3e18);
        vm.prank(ALICE);
        token.approve(BOB, type(uint256).max);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, 3e18, 3e18 + 1));
        vm.prank(BOB);
        token.transferFrom(ALICE, BOB, 3e18 + 1);
        assertEq(token.balanceOf(ALICE), 3e18);
    }

    /// @dev A pull moves the allowance down without an Approval event: only `approve` emits one.
    function test_transferFromEmitsOnlyTransfer() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, 10e18);
        vm.recordLogs();
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, BOB, 4e18);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1);
        assertEq(logs[0].topics[0], IERC20.Transfer.selector);
        assertEq(abi.decode(logs[0].data, (uint256)), 4e18);
    }

    function test_transferFromToTheOwnerItself() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, 10e18);
        vm.prank(ALICE);
        assertTrue(token.transferFrom(DEPLOYER, DEPLOYER, 10e18));
        assertEq(token.balanceOf(DEPLOYER), SUPPLY);
        assertEq(token.allowance(DEPLOYER, ALICE), 0, "a self-directed pull still spends the allowance");
    }

    /// @dev The token address is an ordinary receiver: tokens sent to it are stuck, not burned, and the
    /// supply does not move. The contract has no rescue path to abuse either.
    function test_tokensSentToTheTokenContractStayCounted() public {
        vm.prank(DEPLOYER);
        token.transfer(address(token), 1e18);
        assertEq(token.balanceOf(address(token)), 1e18);
        assertEq(token.totalSupply(), SUPPLY);
    }

    // ---------------------------------------------------------------- fuzz

    /// forge-config: default.fuzz.runs = 1000
    function testFuzz_approveIsExactAndOverwrites(address owner, address spender, uint256 first, uint256 second)
        public
    {
        owner = address(uint160(bound(uint160(owner), 1, type(uint160).max)));
        spender = address(uint160(bound(uint160(spender), 1, type(uint160).max)));
        vm.prank(owner);
        assertTrue(token.approve(spender, first));
        assertEq(token.allowance(owner, spender), first);
        vm.prank(owner);
        assertTrue(token.approve(spender, second));
        assertEq(token.allowance(owner, spender), second);
    }

    /// forge-config: default.fuzz.runs = 1000
    function testFuzz_revert_pullAboveBalanceWithAmpleAllowance(uint256 held, uint256 amount) public {
        held = bound(held, 0, SUPPLY - 1);
        amount = bound(amount, held + 1, type(uint256).max);
        vm.prank(DEPLOYER);
        token.transfer(ALICE, held);
        vm.prank(ALICE);
        token.approve(BOB, type(uint256).max);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, held, amount));
        vm.prank(BOB);
        token.transferFrom(ALICE, BOB, amount);
        assertEq(token.balanceOf(ALICE), held);
    }

    // ---------------------------------------------------------------- a wallet's gas

    /// @dev The token neither checks `gasleft()`, forwards a fixed gas amount, nor catches a failed
    /// call; these pin that each function a holder sends does the same at a wallet's estimate.
    function test_transferSameAtWalletGas() public {
        assertSameAtWalletGas(DEPLOYER, address(token), abi.encodeCall(IERC20.transfer, (ALICE, 1e18)));
    }

    function test_approveSameAtWalletGas() public {
        assertSameAtWalletGas(DEPLOYER, address(token), abi.encodeCall(IERC20.approve, (ALICE, 1e18)));
    }

    function test_transferFromSameAtWalletGas() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, 5e18);
        assertSameAtWalletGas(ALICE, address(token), abi.encodeCall(IERC20.transferFrom, (DEPLOYER, BOB, 5e18)));
    }
}
