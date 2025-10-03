// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {MetaTransferForwarder} from "../src/MetaTransferForwarder.sol";
import {MockUSDC} from "../src/mocks/MockUSDC.sol";
import {MockDAI} from "../src/mocks/MockDAI.sol";

contract MetaTransferForwarderTest is Test {
    MetaTransferForwarder public forwarder;
    MockUSDC public usdc;
    MockDAI public dai;

    address public owner = address(this);
    address public alice = address(0x1);
    address public bob = address(0x2);
    address public relayer = address(0x3);

    uint256 public alicePrivateKey = 0xA11CE;
    uint256 public bobPrivateKey = 0xB0B;

    uint256 public constant INITIAL_BALANCE = 1000e6; // 1000 USDC
    uint256 public constant INITIAL_DAI_BALANCE = 1000e18; // 1000 DAI
    uint256 public constant RELAYER_FEE_BPS = 10; // 0.1%

    event MetaTransferExecuted(
        address indexed from,
        address indexed to,
        address indexed token,
        uint256 amount,
        uint256 nonce,
        address relayer
    );

    event BatchMetaTransferExecuted(
        address indexed from,
        address indexed token,
        uint256 totalAmount,
        uint256 nonce,
        address relayer
    );

    function setUp() public {
        // Deploy contracts
        forwarder = new MetaTransferForwarder(RELAYER_FEE_BPS);
        usdc = new MockUSDC();
        dai = new MockDAI();

        // Set up alice with proper address
        alice = vm.addr(alicePrivateKey);
        bob = vm.addr(bobPrivateKey);

        // Mint tokens to alice
        usdc.mint(alice, INITIAL_BALANCE);
        dai.mint(alice, INITIAL_DAI_BALANCE);

        // Alice approves forwarder
        vm.startPrank(alice);
        usdc.approve(address(forwarder), type(uint256).max);
        dai.approve(address(forwarder), type(uint256).max);
        vm.stopPrank();
    }

    function testValidMetaTransfer() public {
        uint256 amount = 100e6; // 100 USDC
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = forwarder.nonces(alice);

        // Create signature
        bytes32 structHash = keccak256(
            abi.encode(
                forwarder.META_TRANSFER_TYPEHASH(),
                alice,
                bob,
                address(usdc),
                amount,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", forwarder.getDomainSeparator(), structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        // Calculate expected amounts
        uint256 relayerFee = (amount * RELAYER_FEE_BPS) / 10000;
        uint256 expectedBobAmount = amount - relayerFee;

        // Execute meta transfer
        vm.prank(relayer);
        vm.expectEmit(true, true, true, true);
        emit MetaTransferExecuted(alice, bob, address(usdc), amount, nonce, relayer);
        forwarder.executeMetaTransfer(alice, bob, address(usdc), amount, deadline, signature);

        // Verify balances
        assertEq(usdc.balanceOf(bob), expectedBobAmount);
        assertEq(usdc.balanceOf(relayer), relayerFee);
        assertEq(usdc.balanceOf(alice), INITIAL_BALANCE - amount);
        assertEq(forwarder.nonces(alice), nonce + 1);
    }

    function testReplayAttackPrevention() public {
        uint256 amount = 100e6;
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = forwarder.nonces(alice);

        // Create signature
        bytes32 structHash = keccak256(
            abi.encode(
                forwarder.META_TRANSFER_TYPEHASH(),
                alice,
                bob,
                address(usdc),
                amount,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", forwarder.getDomainSeparator(), structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        // Execute first transfer
        vm.prank(relayer);
        forwarder.executeMetaTransfer(alice, bob, address(usdc), amount, deadline, signature);

        // Try to replay - should fail with InvalidSignature
        vm.prank(relayer);
        vm.expectRevert(MetaTransferForwarder.InvalidSignature.selector);
        forwarder.executeMetaTransfer(alice, bob, address(usdc), amount, deadline, signature);
    }

    function testExpiredSignature() public {
        uint256 amount = 100e6;
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = forwarder.nonces(alice);

        // Create signature
        bytes32 structHash = keccak256(
            abi.encode(
                forwarder.META_TRANSFER_TYPEHASH(),
                alice,
                bob,
                address(usdc),
                amount,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", forwarder.getDomainSeparator(), structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        // Move time past deadline
        vm.warp(deadline + 1);

        // Try to execute - should fail
        vm.prank(relayer);
        vm.expectRevert(MetaTransferForwarder.SignatureExpired.selector);
        forwarder.executeMetaTransfer(alice, bob, address(usdc), amount, deadline, signature);
    }

    function testInvalidSignature() public {
        uint256 amount = 100e6;
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = forwarder.nonces(alice);

        // Create signature with wrong private key
        bytes32 structHash = keccak256(
            abi.encode(
                forwarder.META_TRANSFER_TYPEHASH(),
                alice,
                bob,
                address(usdc),
                amount,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", forwarder.getDomainSeparator(), structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(bobPrivateKey, digest); // Wrong key!
        bytes memory signature = abi.encodePacked(r, s, v);

        // Try to execute - should fail
        vm.prank(relayer);
        vm.expectRevert(MetaTransferForwarder.InvalidSignature.selector);
        forwarder.executeMetaTransfer(alice, bob, address(usdc), amount, deadline, signature);
    }

    function testBatchMetaTransfer() public {
        address[] memory recipients = new address[](3);
        recipients[0] = bob;
        recipients[1] = relayer;
        recipients[2] = owner;

        uint256[] memory amounts = new uint256[](3);
        amounts[0] = 50e6;
        amounts[1] = 30e6;
        amounts[2] = 20e6;

        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = forwarder.nonces(alice);

        // Create signature
        bytes32 structHash = keccak256(
            abi.encode(
                forwarder.BATCH_META_TRANSFER_TYPEHASH(),
                alice,
                address(usdc),
                keccak256(abi.encodePacked(recipients)),
                keccak256(abi.encodePacked(amounts)),
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", forwarder.getDomainSeparator(), structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        // Execute batch transfer
        vm.prank(relayer);
        vm.expectEmit(true, true, false, true);
        emit BatchMetaTransferExecuted(alice, address(usdc), 100e6, nonce, relayer);
        forwarder.executeBatchMetaTransfer(
            alice,
            address(usdc),
            recipients,
            amounts,
            deadline,
            signature
        );

        // Verify balances (with fees deducted)
        uint256 fee0 = (50e6 * RELAYER_FEE_BPS) / 10000;
        uint256 fee1 = (30e6 * RELAYER_FEE_BPS) / 10000;
        uint256 fee2 = (20e6 * RELAYER_FEE_BPS) / 10000;

        assertEq(usdc.balanceOf(bob), 50e6 - fee0);
        assertEq(usdc.balanceOf(relayer), 30e6 - fee1 + fee0 + fee1 + fee2); // Receives transfers and all fees
        assertEq(usdc.balanceOf(owner), 20e6 - fee2);
    }

    function testBatchArrayLengthMismatch() public {
        address[] memory recipients = new address[](2);
        recipients[0] = bob;
        recipients[1] = relayer;

        uint256[] memory amounts = new uint256[](3); // Wrong length!
        amounts[0] = 50e6;
        amounts[1] = 30e6;
        amounts[2] = 20e6;

        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = forwarder.nonces(alice);

        bytes32 structHash = keccak256(
            abi.encode(
                forwarder.BATCH_META_TRANSFER_TYPEHASH(),
                alice,
                address(usdc),
                keccak256(abi.encodePacked(recipients)),
                keccak256(abi.encodePacked(amounts)),
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", forwarder.getDomainSeparator(), structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        vm.prank(relayer);
        vm.expectRevert(MetaTransferForwarder.ArrayLengthMismatch.selector);
        forwarder.executeBatchMetaTransfer(
            alice,
            address(usdc),
            recipients,
            amounts,
            deadline,
            signature
        );
    }

    function testGasComparison() public {
        uint256 amount = 100e6;

        // Standard transfer gas cost
        vm.prank(alice);
        uint256 gasBefore = gasleft();
        usdc.transfer(bob, amount);
        uint256 standardGas = gasBefore - gasleft();

        // Reset balance
        vm.prank(bob);
        usdc.transfer(alice, amount);

        // Meta transfer gas cost
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = forwarder.nonces(alice);

        bytes32 structHash = keccak256(
            abi.encode(
                forwarder.META_TRANSFER_TYPEHASH(),
                alice,
                bob,
                address(usdc),
                amount,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", forwarder.getDomainSeparator(), structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        vm.prank(relayer);
        gasBefore = gasleft();
        forwarder.executeMetaTransfer(alice, bob, address(usdc), amount, deadline, signature);
        uint256 metaGas = gasBefore - gasleft();

        console2.log("Standard transfer gas:", standardGas);
        console2.log("Meta transfer gas:", metaGas);
        console2.log("User pays: 0 gas (relayer pays)");
        console2.log("Gas overhead:", metaGas - standardGas);
    }

    function testWithDAI() public {
        uint256 amount = 100e18; // 100 DAI
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = forwarder.nonces(alice);

        bytes32 structHash = keccak256(
            abi.encode(
                forwarder.META_TRANSFER_TYPEHASH(),
                alice,
                bob,
                address(dai),
                amount,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", forwarder.getDomainSeparator(), structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        uint256 relayerFee = (amount * RELAYER_FEE_BPS) / 10000;
        uint256 expectedBobAmount = amount - relayerFee;

        vm.prank(relayer);
        forwarder.executeMetaTransfer(alice, bob, address(dai), amount, deadline, signature);

        assertEq(dai.balanceOf(bob), expectedBobAmount);
        assertEq(dai.balanceOf(relayer), relayerFee);
    }

    function testSetRelayerFee() public {
        uint256 newFee = 20; // 0.2%

        vm.expectEmit(true, true, true, true);
        emit MetaTransferForwarder.RelayerFeeUpdated(RELAYER_FEE_BPS, newFee);
        forwarder.setRelayerFee(newFee);

        assertEq(forwarder.relayerFeeBps(), newFee);
    }

    function testSetRelayerFeeOnlyOwner() public {
        uint256 newFee = 20;

        vm.prank(alice);
        vm.expectRevert(MetaTransferForwarder.OnlyOwner.selector);
        forwarder.setRelayerFee(newFee);
    }

    function testSetRelayerFeeInvalidFee() public {
        uint256 invalidFee = 101; // > 1%

        vm.expectRevert(MetaTransferForwarder.InvalidFee.selector);
        forwarder.setRelayerFee(invalidFee);
    }

    function testZeroRelayerFee() public {
        // Deploy with zero fee
        MetaTransferForwarder zeroFeeForwarder = new MetaTransferForwarder(0);

        vm.prank(alice);
        usdc.approve(address(zeroFeeForwarder), type(uint256).max);

        uint256 amount = 100e6;
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = zeroFeeForwarder.nonces(alice);

        bytes32 domainSep = zeroFeeForwarder.getDomainSeparator();
        bytes32 structHash = keccak256(
            abi.encode(
                zeroFeeForwarder.META_TRANSFER_TYPEHASH(),
                alice,
                bob,
                address(usdc),
                amount,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", domainSep, structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        vm.prank(relayer);
        zeroFeeForwarder.executeMetaTransfer(alice, bob, address(usdc), amount, deadline, signature);

        // Bob should receive full amount, relayer gets nothing
        assertEq(usdc.balanceOf(bob), amount);
        assertEq(usdc.balanceOf(relayer), 0);
    }

    function testFuzzMetaTransfer(uint256 amount, uint256 timeOffset) public {
        // Bound inputs to reasonable ranges
        amount = bound(amount, 1e6, INITIAL_BALANCE);
        timeOffset = bound(timeOffset, 0, 1 hours);

        uint256 deadline = block.timestamp + timeOffset;
        uint256 nonce = forwarder.nonces(alice);

        bytes32 structHash = keccak256(
            abi.encode(
                forwarder.META_TRANSFER_TYPEHASH(),
                alice,
                bob,
                address(usdc),
                amount,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", forwarder.getDomainSeparator(), structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        uint256 relayerFee = (amount * RELAYER_FEE_BPS) / 10000;
        uint256 expectedBobAmount = amount - relayerFee;

        uint256 aliceBalanceBefore = usdc.balanceOf(alice);

        vm.prank(relayer);
        forwarder.executeMetaTransfer(alice, bob, address(usdc), amount, deadline, signature);

        assertEq(usdc.balanceOf(bob), expectedBobAmount);
        assertEq(usdc.balanceOf(relayer), relayerFee);
        assertEq(usdc.balanceOf(alice), aliceBalanceBefore - amount);
    }
}
