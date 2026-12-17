// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test, Vm} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {FrenzyToken} from "../src/FrenzyToken.sol";

/// @notice Stands in for the launch factory: deploys the token with CREATE2 and pays the supply out.
contract FactoryStub {
    function deploy(bytes32 salt) external returns (FrenzyToken token) {
        token = new FrenzyToken{salt: salt}();
    }

    function pay(FrenzyToken token, address to, uint256 amount) external returns (bool) {
        return token.transfer(to, amount);
    }
}

contract FrenzyTokenTest is Test {
    uint256 constant SUPPLY = 1_000_000_000e18;

    FrenzyToken token;

    address constant DEPLOYER = address(0xD3910);
    address constant ALICE = address(0xA11CE);
    address constant BOB = address(0xB0B);
    address constant CAROL = address(0xCA201);

    function setUp() public {
        vm.prank(DEPLOYER);
        token = new FrenzyToken();
    }

    // ---------------------------------------------------------------- metadata and supply

    function test_metadata() public view {
        assertEq(token.name(), "Frenzy by TokenWorks");
        assertEq(token.symbol(), "FRENZY");
        assertEq(token.decimals(), 18);
        assertEq(token.IMAGE_URI(), "ipfs://bafybeih353f2tznzddfpg6adj5xq3walyvsqmgy2d42zj3vtodlaboyvzq");
    }

    function test_supplyIsOneBillionAtEighteenDecimals() public view {
        assertEq(token.INITIAL_SUPPLY(), SUPPLY);
        assertEq(token.INITIAL_SUPPLY(), 1_000_000_000 * 10 ** uint256(token.decimals()));
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_wholeSupplyMintedToDeployer() public view {
        assertEq(token.balanceOf(DEPLOYER), SUPPLY);
        assertEq(token.balanceOf(address(this)), 0);
        assertEq(token.balanceOf(address(token)), 0);
    }

    function test_constructorEmitsOneMintTransfer() public {
        vm.recordLogs();
        vm.prank(ALICE);
        FrenzyToken fresh = new FrenzyToken();
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1, "exactly one event at deployment");
        assertEq(logs[0].emitter, address(fresh));
        assertEq(logs[0].topics[0], IERC20.Transfer.selector);
        assertEq(logs[0].topics[1], bytes32(0), "minted from the zero address");
        assertEq(logs[0].topics[2], bytes32(uint256(uint160(ALICE))));
        assertEq(abi.decode(logs[0].data, (uint256)), SUPPLY);
    }

    /// @dev A factory deploys the launch, so the supply belongs to the factory (`msg.sender`), never to
    /// the externally owned account that started the transaction (`tx.origin`).
    function test_supplyGoesToTheDeployingContractNotTxOrigin() public {
        FactoryStub factory = new FactoryStub();
        vm.prank(ALICE, ALICE);
        FrenzyToken launched = factory.deploy(bytes32(uint256(7)));
        assertEq(launched.balanceOf(address(factory)), SUPPLY);
        assertEq(launched.balanceOf(ALICE), 0);
        assertEq(launched.totalSupply(), SUPPLY);
    }

    function test_create2AddressDependsOnlyOnFactoryAndSalt() public {
        FactoryStub factory = new FactoryStub();
        bytes32 salt = bytes32(uint256(42));
        address predicted = vm.computeCreate2Address(salt, keccak256(type(FrenzyToken).creationCode), address(factory));
        assertEq(address(factory.deploy(salt)), predicted, "the creation code takes no constructor arguments");
    }

    // ---------------------------------------------------------------- launch flows

    /// @dev The launch as the factory performs it: 10% to the swarm's distributor, 80% to the pool,
    /// the last 10% to the requester. Every leg arrives whole, and claims leave the distributor whole.
    function test_launchFlowsMoveExactlyWhatTheySay() public {
        FactoryStub factory = new FactoryStub();
        FrenzyToken launched = factory.deploy(bytes32(uint256(1)));
        address distributor = address(0xD157);
        address poolManager = address(0x9001);
        address remainderTo = address(0x2E3A1);

        uint256 swarm = (SUPPLY * 1_000) / 10_000;
        uint256 pool = (SUPPLY * 8_000) / 10_000;
        uint256 remainder = SUPPLY - swarm - pool;

        assertTrue(factory.pay(launched, distributor, swarm));
        assertTrue(factory.pay(launched, poolManager, pool));
        assertTrue(factory.pay(launched, remainderTo, remainder));

        assertEq(launched.balanceOf(distributor), 100_000_000e18);
        assertEq(launched.balanceOf(poolManager), 800_000_000e18);
        assertEq(launched.balanceOf(remainderTo), 100_000_000e18);
        assertEq(launched.balanceOf(address(factory)), 0);

        vm.prank(distributor);
        assertTrue(launched.transfer(CAROL, swarm));
        assertEq(launched.balanceOf(CAROL), swarm);
        assertEq(launched.balanceOf(distributor), 0);

        vm.prank(poolManager);
        assertTrue(launched.transfer(BOB, 1e18));
        vm.prank(BOB);
        assertTrue(launched.transfer(poolManager, 1e18));
        assertEq(launched.balanceOf(poolManager), pool);
        assertEq(launched.totalSupply(), SUPPLY);
    }

    // ---------------------------------------------------------------- transfer

    function test_transferMovesExactAmountAndEmits() public {
        vm.expectEmit(true, true, false, true, address(token));
        emit IERC20.Transfer(DEPLOYER, ALICE, 250e18);
        vm.prank(DEPLOYER);
        assertTrue(token.transfer(ALICE, 250e18));
        assertEq(token.balanceOf(ALICE), 250e18);
        assertEq(token.balanceOf(DEPLOYER), SUPPLY - 250e18);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_transferOfWholeBalanceAndOfZero() public {
        vm.prank(DEPLOYER);
        assertTrue(token.transfer(ALICE, SUPPLY));
        assertEq(token.balanceOf(DEPLOYER), 0);
        assertEq(token.balanceOf(ALICE), SUPPLY);
        vm.prank(BOB);
        assertTrue(token.transfer(ALICE, 0), "a zero transfer is a valid ERC-20 transfer");
        assertEq(token.balanceOf(ALICE), SUPPLY);
    }

    function test_transferToSelfChangesNothing() public {
        vm.prank(DEPLOYER);
        assertTrue(token.transfer(DEPLOYER, 5e18));
        assertEq(token.balanceOf(DEPLOYER), SUPPLY);
    }

    function test_revert_transferMoreThanBalance() public {
        vm.prank(DEPLOYER);
        token.transfer(ALICE, 10e18);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, 10e18, 10e18 + 1));
        vm.prank(ALICE);
        token.transfer(BOB, 10e18 + 1);
        assertEq(token.balanceOf(ALICE), 10e18);
        assertEq(token.balanceOf(BOB), 0);
    }

    function test_revert_transferFromAnEmptyAccount() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, BOB, 0, 1));
        vm.prank(BOB);
        token.transfer(ALICE, 1);
    }

    function test_revert_transferToZeroAddress() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(DEPLOYER);
        token.transfer(address(0), 1e18);
        assertEq(token.totalSupply(), SUPPLY, "sending to the zero address is not a burn");
    }

    // ---------------------------------------------------------------- approve and transferFrom

    function test_approveSetsAllowanceAndEmits() public {
        vm.expectEmit(true, true, false, true, address(token));
        emit IERC20.Approval(DEPLOYER, ALICE, 77e18);
        vm.prank(DEPLOYER);
        assertTrue(token.approve(ALICE, 77e18));
        assertEq(token.allowance(DEPLOYER, ALICE), 77e18);
        vm.prank(DEPLOYER);
        assertTrue(token.approve(ALICE, 3e18));
        assertEq(token.allowance(DEPLOYER, ALICE), 3e18, "approve overwrites, it does not add");
    }

    function test_revert_approveZeroSpender() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        vm.prank(DEPLOYER);
        token.approve(address(0), 1);
    }

    function test_transferFromSpendsAllowance() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, 100e18);
        vm.expectEmit(true, true, false, true, address(token));
        emit IERC20.Transfer(DEPLOYER, BOB, 60e18);
        vm.prank(ALICE);
        assertTrue(token.transferFrom(DEPLOYER, BOB, 60e18));
        assertEq(token.balanceOf(BOB), 60e18);
        assertEq(token.balanceOf(ALICE), 0);
        assertEq(token.balanceOf(DEPLOYER), SUPPLY - 60e18);
        assertEq(token.allowance(DEPLOYER, ALICE), 40e18);
    }

    function test_unlimitedAllowanceIsNotSpent() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, type(uint256).max);
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, BOB, 60e18);
        assertEq(token.allowance(DEPLOYER, ALICE), type(uint256).max);
    }

    function test_revert_transferFromWithoutAllowance() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, ALICE, 0, 1));
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, ALICE, 1);
        assertEq(token.balanceOf(DEPLOYER), SUPPLY);
    }

    function test_revert_transferFromBeyondAllowance() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, 10e18);
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, ALICE, 10e18, 10e18 + 1)
        );
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, BOB, 10e18 + 1);
    }

    function test_revert_transferFromBeyondBalance() public {
        vm.prank(DEPLOYER);
        token.transfer(ALICE, 5e18);
        vm.prank(ALICE);
        token.approve(BOB, 100e18);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, 5e18, 6e18));
        vm.prank(BOB);
        token.transferFrom(ALICE, BOB, 6e18);
        assertEq(token.allowance(ALICE, BOB), 100e18, "a reverted pull spends no allowance");
    }

    function test_revert_transferFromToZeroAddress() public {
        vm.prank(DEPLOYER);
        token.approve(ALICE, 10e18);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, address(0), 1e18);
    }

    /// @dev The deployer is the address a token would most plausibly trust. Here it is an ordinary
    /// holder: it cannot pull a balance it was never approved for.
    function test_revert_deployerCannotPullAHoldersBalance() public {
        vm.prank(DEPLOYER);
        token.transfer(ALICE, 10e18);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, DEPLOYER, 0, 1));
        vm.prank(DEPLOYER);
        token.transferFrom(ALICE, DEPLOYER, 1);
    }

    // ---------------------------------------------------------------- no privileged surface

    function test_noMintBurnOrAdminFunctionExists() public {
        vm.prank(DEPLOYER);
        token.transfer(ALICE, 1_000e18);
        string[26] memory signatures = [
            "mint(address,uint256)",
            "mint(uint256)",
            "mint()",
            "issue(uint256)",
            "burn(uint256)",
            "burn(address,uint256)",
            "burnFrom(address,uint256)",
            "owner()",
            "setOwner(address)",
            "transferOwnership(address)",
            "renounceOwnership()",
            "upgradeTo(address)",
            "initialize(address)",
            "setMinter(address)",
            "pause()",
            "unpause()",
            "blacklist(address)",
            "blocklist(address)",
            "freeze(address)",
            "freezeAccount(address)",
            "setBlacklist(address,bool)",
            "setBlocked(address,bool)",
            "lock(address)",
            "disableTransfers()",
            "setTransfersEnabled(bool)",
            "seize(address)"
        ];
        address[3] memory callers = [DEPLOYER, ALICE, BOB];
        for (uint256 i = 0; i < signatures.length; i++) {
            bytes memory data = abi.encodeWithSignature(signatures[i], ALICE, uint256(1e18));
            for (uint256 j = 0; j < callers.length; j++) {
                vm.prank(callers[j]);
                (bool ok,) = address(token).call(data);
                assertFalse(ok, signatures[i]);
            }
        }
        assertEq(token.totalSupply(), SUPPLY);
        assertEq(token.balanceOf(ALICE), 1_000e18);
        assertEq(token.balanceOf(DEPLOYER), SUPPLY - 1_000e18);
        vm.prank(ALICE);
        assertTrue(token.transfer(BOB, 1_000e18), "the holder still transfers freely");
    }

    function test_revert_tokenAcceptsNoEther() public {
        vm.deal(ALICE, 1 ether);
        vm.prank(ALICE);
        (bool ok,) = address(token).call{value: 1 ether}("");
        assertFalse(ok, "no receive or fallback");
        assertEq(address(token).balance, 0);
    }

    /// @dev The launch floor's own walk: only bytes execution can reach count as instructions.
    function test_runtimeHasNoDelegatecallCallcodeOrSelfdestruct() public view {
        bytes memory runtime = address(token).code;
        assertGt(runtime.length, 0);
        assertLe(runtime.length, 24_576, "EIP-170");
        bool reachable = true;
        for (uint256 i = 0; i < runtime.length; i++) {
            uint8 op = uint8(runtime[i]);
            if (op == 0x5B) reachable = true;
            if (op >= 0x60 && op <= 0x7F) {
                i += (op - 0x5F);
                continue;
            }
            if (reachable) {
                assertTrue(op != 0xF4, "DELEGATECALL");
                assertTrue(op != 0xF2, "CALLCODE");
                assertTrue(op != 0xFF, "SELFDESTRUCT");
            }
            if (op == 0x00 || op == 0x56 || op == 0xF3 || op == 0xFD || op == 0xFE || op == 0xFF) reachable = false;
        }
    }

    // ---------------------------------------------------------------- fuzz

    function testFuzz_transferConservesBalances(address to, uint256 amount) public {
        vm.assume(to != address(0) && to != DEPLOYER);
        amount = bound(amount, 0, SUPPLY);
        vm.prank(DEPLOYER);
        assertTrue(token.transfer(to, amount));
        assertEq(token.balanceOf(to), amount, "the recipient receives exactly what was sent");
        assertEq(token.balanceOf(DEPLOYER), SUPPLY - amount);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function testFuzz_revert_transferAboveBalance(uint256 held, uint256 amount) public {
        held = bound(held, 0, SUPPLY - 1);
        amount = bound(amount, held + 1, type(uint256).max);
        vm.prank(DEPLOYER);
        token.transfer(ALICE, held);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, held, amount));
        vm.prank(ALICE);
        token.transfer(BOB, amount);
    }

    function testFuzz_transferFromSpendsExactly(uint256 allowed, uint256 amount) public {
        allowed = bound(allowed, 0, type(uint256).max - 1);
        amount = bound(amount, 0, allowed < SUPPLY ? allowed : SUPPLY);
        vm.prank(DEPLOYER);
        token.approve(ALICE, allowed);
        vm.prank(ALICE);
        assertTrue(token.transferFrom(DEPLOYER, BOB, amount));
        assertEq(token.balanceOf(BOB), amount);
        assertEq(token.balanceOf(DEPLOYER), SUPPLY - amount);
        assertEq(token.allowance(DEPLOYER, ALICE), allowed - amount);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function testFuzz_revert_transferFromAboveAllowance(uint256 allowed, uint256 amount) public {
        allowed = bound(allowed, 0, SUPPLY - 1);
        amount = bound(amount, allowed + 1, SUPPLY);
        vm.prank(DEPLOYER);
        token.approve(ALICE, allowed);
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, ALICE, allowed, amount)
        );
        vm.prank(ALICE);
        token.transferFrom(DEPLOYER, BOB, amount);
    }

    function testFuzz_supplyIsTheSameWhoeverDeploys(address deployer) public {
        vm.assume(deployer != address(0));
        vm.prank(deployer);
        FrenzyToken fresh = new FrenzyToken();
        assertEq(fresh.totalSupply(), SUPPLY);
        assertEq(fresh.balanceOf(deployer), SUPPLY);
    }
}
