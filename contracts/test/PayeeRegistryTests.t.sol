// SPDX-License-Identifier: MIT
// PayeeRegistryTests — PayeeRegistry tests (Aevum Builder Challenge #1 §5, §6).
// Registry originals by Liena.

pragma solidity ^0.8.28;

import {PayeeLockTestBase} from "./common/PayeeLockTestBase.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";

contract PayeeRegistryTests is PayeeLockTestBase {
    // ── TR_REG_01: registerPayee happy path ────────────────────────────────
    function test_TR_REG_01_registerPayee_happyPath() public {
        (address payee2,) = makeAddrAndKey("payee2");
        address payout2 = makeAddr("payout2");
        address signer2 = makeAddr("signer2");
        bytes32 payeeId2 = keccak256("PayeeLock-T1-payee-B");
        uint256 validUntil = block.timestamp + 100;

        vm.prank(attester);
        vm.expectEmit(true, true, true, true, address(registry));
        emit PayeeRegistry.PayeeRegistered(
            payeeId2, 1, payout2, signer2, attester, uint8(PayeeRegistry.Assurance.L1), block.timestamp, validUntil
        );
        uint256 version = registry.registerPayee(
            payeeId2, payout2, signer2, uint8(PayeeRegistry.Assurance.L1), keccak256("n2"), keccak256("e2"), 0, validUntil
        );
        assertEq(version, 1);
        PayeeRegistry.Binding memory b = registry.getActiveBinding(payeeId2);
        assertEq(b.version, 1);
        assertEq(b.payout, payout2);
        assertEq(b.signer, signer2);
        assertEq(b.attester, attester);
        assertEq(uint8(b.assuranceLevel), uint8(PayeeRegistry.Assurance.L1));
        assertEq(b.validUntil, validUntil);
        assertTrue(b.active);
        assertEq(registry.pendingVersion(payeeId2), 0);
        assertTrue(registry.isRegistered(payeeId2));
    }

    // ── TR_REG_02: registerPayee without attestation rejected ──────────────
    function test_TR_REG_02_registerWithoutAttester_reverts() public {
        (address payee2,) = makeAddrAndKey("payee2");
        // The test contract deployed the registry and is therefore the bootstrapped initial attester;
        // the unauthorized caller must be a different account.
        vm.prank(other);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.registerPayee(keccak256("payeeC"), makeAddr("p"), payee2, 0, bytes32(0), bytes32(0), 0, block.timestamp + 10);
    }

    // ── TR_REG_03: duplicate payee rejected ────────────────────────────────
    function test_TR_REG_03_duplicateRegister_reverts() public {
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.PayeeAlreadyRegistered.selector);
        registry.registerPayee(
            payeeId, payout, payee, uint8(PayeeRegistry.Assurance.L0), bytes32(0), bytes32(0), 0, block.timestamp + 10
        );
    }

    // ── TR_REG_04: registerPayee with zero address args rejected ───────────
    function test_TR_REG_04_invalidBinding_reverts() public {
        bytes32 payeeIdZero = keccak256("reg04");
        vm.prank(attester);
        // zero payeeId
        vm.expectRevert(PayeeRegistry.PayeeIdZero.selector);
        registry.registerPayee(bytes32(0), payout, payee, 0, bytes32(0), bytes32(0), 0, block.timestamp + 10);
        // zero payout
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.InvalidPayout.selector);
        registry.registerPayee(payeeIdZero, address(0), payee, 0, bytes32(0), bytes32(0), 0, block.timestamp + 10);
        // zero signer (payout ok)
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.InvalidSigner.selector);
        registry.registerPayee(payeeIdZero, payout, address(0), 0, bytes32(0), bytes32(0), 0, block.timestamp + 10);
        // invalid assurance level
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.AssuranceLevelInvalid.selector);
        registry.registerPayee(payeeIdZero, payout, payee, 4, bytes32(0), bytes32(0), 0, block.timestamp + 10);
        // expired window
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.InvalidValidityWindow.selector);
        registry.registerPayee(payeeIdZero, payout, payee, 0, bytes32(0), bytes32(0), 0, block.timestamp - 1);
    }

    // ── TR_REG_05: attester revocation blocks registration ─────────────────
    function test_TR_REG_05_revokedAttester_reverts() public {
        vm.prank(attester);
        registry.revokeAttester(attester);
        assertFalse(registry.isAttester(attester));
        (bool authorized, , uint256 revokedAt) = registry.attesterRecord(attester);
        assertFalse(authorized);
        assertEq(revokedAt, block.timestamp);
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.registerPayee(keccak256("payeeD"), makeAddr("p"), makeAddr("s"), 0, bytes32(0), bytes32(0), 0, block.timestamp + 10);
    }

    // ── TR_REG_06: scheduleRotation before timelock → TimelockNotElapsed ───
    function test_TR_REG_06_activateRotationBeforeTimelock_reverts() public {
        address newPayout = makeAddr("newPayout");
        address newSigner = makeAddr("newSigner");
        uint256 validUntil = block.timestamp + 30 days;
        // schedule ok; activate immediately → TimelockNotElapsed
        vm.prank(attester);
        registry.scheduleRotation(payeeId, newPayout, newSigner, 0, bytes32(0), bytes32(0), validUntil);
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.TimelockNotElapsed.selector);
        registry.activateRotation(payeeId);
    }

    // ── TR_REG_07: rotation activation after timelock ──────────────────────
    function test_TR_REG_07_rotation_activatesAfterTimelock() public {
        address newPayout = makeAddr("newPayout");
        address newSigner = makeAddr("newSigner");
        uint256 validUntil = block.timestamp + 30 days;

        vm.prank(attester);
        registry.scheduleRotation(payeeId, newPayout, newSigner, 0, bytes32(0), bytes32(0), validUntil);
        assertEq(registry.pendingVersion(payeeId), 2);
        PayeeRegistry.Binding memory still = registry.getActiveBinding(payeeId);
        assertEq(still.version, 1);
        assertEq(still.payout, payout);
        assertEq(still.supersededAt, 0);

        vm.warp(block.timestamp + TEST_TIMELOCK_SECS);
        vm.prank(attester);
        registry.activateRotation(payeeId);
        PayeeRegistry.Binding memory b = registry.getActiveBinding(payeeId);
        assertEq(b.version, 2);
        assertEq(b.payout, newPayout);
        assertEq(b.signer, newSigner);
        assertTrue(b.active);
        PayeeRegistry.Binding memory v1 = registry.getBinding(payeeId, 1);
        assertEq(v1.supersededAt, block.timestamp);
    }

    // ── TR_REG_08: cancelled rotation cannot activate ──────────────────────
    function test_TR_REG_08_cancelScheduledRotation_blocksActivation() public {
        vm.prank(attester);
        registry.scheduleRotation(payeeId, makeAddr("newPayout"), makeAddr("newSigner"), 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        vm.expectEmit(true, true, true, true, address(registry));
        emit PayeeRegistry.PayeeBindingCancelled(payeeId, 2, block.timestamp);
        vm.prank(attester);
        registry.cancelScheduledRotation(payeeId);
        assertEq(registry.pendingVersion(payeeId), 2);
        PayeeRegistry.Binding memory p = registry.getBinding(payeeId, 2);
        assertTrue(p.rotationCancelled);
        vm.warp(block.timestamp + TEST_TIMELOCK_SECS);
        vm.expectRevert(PayeeRegistry.RotationAlreadyCancelled.selector);
        vm.prank(attester);
        registry.activateRotation(payeeId);
        // Old binding remains active after cancel.
        PayeeRegistry.Binding memory still = registry.getActiveBinding(payeeId);
        assertEq(still.version, 1);
    }

    // ── TR_REG_09: cancel/activate with no rotation pending ────────────────
    function test_TR_REG_09_noRotationPending_reverts() public {
        vm.expectRevert(PayeeRegistry.NoScheduledRotation.selector);
        vm.prank(attester);
        registry.activateRotation(payeeId);
        vm.expectRevert(PayeeRegistry.PayeeNotRegistered.selector);
        registry.getActiveBinding(keccak256("no-such-payee"));
    }

    // ── TR_REG_10: double-cancel blocked ───────────────────────────────────
    function test_TR_REG_10_doubleCancel_reverts() public {
        vm.prank(attester);
        registry.scheduleRotation(payeeId, makeAddr("np"), makeAddr("ns"), 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        vm.prank(attester);
        registry.cancelScheduledRotation(payeeId);
        vm.expectRevert(PayeeRegistry.RotationAlreadyCancelled.selector);
        vm.prank(attester);
        registry.cancelScheduledRotation(payeeId);
    }

    // ── TR_REG_11: attester management events + idempotence ───────────────
    function test_TR_REG_11_attesterManagement() public {
        address newAttester = makeAddr("newAttester");
        vm.expectEmit(true, false, false, false, address(registry));
        emit PayeeRegistry.AttesterAuthorized(newAttester);
        registry.authorizeAttester(newAttester);
        assertTrue(registry.isAttester(newAttester));
        vm.expectRevert(PayeeRegistry.AttesterAlreadyAuthorized.selector);
        registry.authorizeAttester(newAttester);
        vm.expectRevert(PayeeRegistry.AttesterZero.selector);
        registry.authorizeAttester(address(0));
        // Revoking a non-authorized target as an authorized caller → AttesterNotAuthorized.
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.AttesterNotAuthorized.selector);
        registry.revokeAttester(makeAddr("notAuthorized"));
        // Revoking with a non-authorized caller → AttesterUnauthorized.
        vm.prank(other);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.revokeAttester(newAttester);
        // Authorized caller can revoke.
        vm.prank(newAttester);
        registry.revokeAttester(newAttester);
        assertFalse(registry.isAttester(newAttester));
    }

    // ── TR_REG_12: scheduleRotation requires caller attestation ────────────
    function test_TR_REG_12_rotation_requiresCallerAttestation() public {
        // Revoke the active binding's attester; the revoked attester can no longer schedule.
        vm.prank(attester);
        registry.revokeAttester(attester);
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.scheduleRotation(payeeId, makeAddr("np"), makeAddr("ns"), 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        // Cancel also requires the active binding's attester to be authorized.
        address attester2 = makeAddr("attester2");
        registry.authorizeAttester(attester2);
        vm.prank(attester2);
        registry.scheduleRotation(payeeId, makeAddr("np2"), makeAddr("ns2"), 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        // attester2 is not the active binding's attester and attester is revoked — still schedulable by attester2
        // (attester2 is authorized), but cancel is denied while active attester revoked:
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        vm.prank(attester2);
        registry.cancelScheduledRotation(payeeId);
    }

    // ── TR_REG_13: authorizeAttester requires an authorized caller ─────────
    // Regression for the open-authorization defect (local Anvil PoC 2026-11-30).
    function test_TR_REG_13_authorizeAttester_unauthorizedCaller_reverts() public {
        address attacker = makeAddr("attacker");
        uint256 countBefore = registry.attesterCount();
        assertFalse(registry.isAttester(attacker));
        // self-authorization
        vm.prank(attacker);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.authorizeAttester(attacker);
        // authorizing a third party
        vm.prank(attacker);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.authorizeAttester(makeAddr("accomplice"));
        // payee / payout / payer roles carry no attester rights either
        vm.prank(payee);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.authorizeAttester(payee);
        assertFalse(registry.isAttester(attacker));
        assertFalse(registry.isAttester(payee));
        assertEq(registry.attesterCount(), countBefore);
        // a revoked attester loses the right to authorize (including re-authorizing itself)
        vm.prank(attester);
        registry.revokeAttester(attester);
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.authorizeAttester(attester);
        // positive control: an authorized attester can authorize, and state actually changes
        vm.expectEmit(true, false, false, false, address(registry));
        emit PayeeRegistry.AttesterAuthorized(attacker);
        registry.authorizeAttester(attacker); // caller = deployer (test contract)
        assertTrue(registry.isAttester(attacker));
        assertEq(registry.attesterCount(), countBefore);
    }

    // ── TR_REG_14: the full takeover sequence fails at step 3 ──────────────
    // Mirrors evidence ATTESTER_OPEN_AUTHZ_LOCAL_POC_20261130T163348Z.txt steps [1]–[8].
    function test_TR_REG_14_takeoverSequence_failsAtStep3() public {
        address attacker = makeAddr("attacker");
        address attackerPayout = address(0x6666666666666666666666666666666666666666);
        // [1] before
        PayeeRegistry.Binding memory before_ = registry.getActiveBinding(payeeId);
        assertEq(before_.version, 1);
        assertEq(before_.payout, payout);
        assertEq(before_.attester, attester);
        // [2] attacker is not an attester
        assertFalse(registry.isAttester(attacker));
        // [3] attacker (never authorized by anyone) calls authorizeAttester(attacker) → REVERTS
        vm.prank(attacker);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.authorizeAttester(attacker);
        assertFalse(registry.isAttester(attacker));
        // [4] every later step of the sequence is therefore also denied: schedule rotation
        vm.prank(attacker);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.scheduleRotation(payeeId, attackerPayout, attacker, 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        assertEq(registry.pendingVersion(payeeId), 0);
        // [5] revoke the legitimate attester
        vm.prank(attacker);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.revokeAttester(attester);
        assertTrue(registry.isAttester(attester));
        // [6] advance past the timelock
        vm.warp(block.timestamp + TEST_TIMELOCK_SECS + 1);
        // [7] activate: nothing is scheduled
        vm.prank(attacker);
        vm.expectRevert(PayeeRegistry.NoScheduledRotation.selector);
        registry.activateRotation(payeeId);
        // [8] after: binding unchanged
        PayeeRegistry.Binding memory after_ = registry.getActiveBinding(payeeId);
        assertEq(after_.version, 1);
        assertEq(after_.payout, payout);
        assertEq(after_.signer, payee);
        assertEq(after_.attester, attester);
        assertTrue(after_.active);
    }

    // ── TR_REG_15: deployer is the bootstrapped initial attester ───────────
    function test_TR_REG_15_deployerBootstrappedAsInitialAttester() public {
        address deployer = makeAddr("deployer");
        vm.expectEmit(true, false, false, false);
        emit PayeeRegistry.AttesterAuthorized(deployer);
        vm.prank(deployer);
        PayeeRegistry fresh = new PayeeRegistry(TEST_TIMELOCK_SECS);
        assertTrue(fresh.isAttester(deployer));
        assertEq(fresh.attesterCount(), 1);
        (bool authorized, uint256 authorizedAt, uint256 revokedAt) = fresh.attesterRecord(deployer);
        assertTrue(authorized);
        assertEq(authorizedAt, block.timestamp);
        assertEq(revokedAt, 0);
        // nobody else — including this test contract — has attester rights on the fresh registry
        assertFalse(fresh.isAttester(address(this)));
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        fresh.authorizeAttester(address(this));
        // deployer can hand over to a designated attester and step down
        vm.prank(deployer);
        fresh.authorizeAttester(attester);
        assertEq(fresh.attesterCount(), 2);
        vm.prank(deployer);
        fresh.revokeAttester(deployer);
        assertFalse(fresh.isAttester(deployer));
        assertTrue(fresh.isAttester(attester));
        assertEq(fresh.attesterCount(), 1);
    }

    // ── TR_REG_16: the last attester cannot be revoked ─────────────────────
    function test_TR_REG_16_lastAttesterCannotBeRevoked() public {
        assertEq(registry.attesterCount(), 2); // deployer (test contract) + attester
        vm.prank(attester);
        registry.revokeAttester(address(this));
        assertEq(registry.attesterCount(), 1);
        // sole remaining attester cannot revoke itself → registry stays manageable
        vm.prank(attester);
        vm.expectRevert(PayeeRegistry.LastAttester.selector);
        registry.revokeAttester(attester);
        assertTrue(registry.isAttester(attester));
        assertEq(registry.attesterCount(), 1);
        // after adding a second attester, revocation works again
        address attester2 = makeAddr("attester2");
        vm.prank(attester);
        registry.authorizeAttester(attester2);
        vm.prank(attester2);
        registry.revokeAttester(attester);
        assertFalse(registry.isAttester(attester));
        assertEq(registry.attesterCount(), 1);
    }

    // ── TR_REG_17: revoking an attester voids its pending rotation ─────────
    function test_TR_REG_17_revokedAttesterPendingRotation_cannotActivate() public {
        address rogue = makeAddr("rogueAttester");
        address roguePayout = makeAddr("roguePayout");
        registry.authorizeAttester(rogue); // legitimately authorized, later found hostile
        vm.prank(rogue);
        registry.scheduleRotation(payeeId, roguePayout, rogue, 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        assertEq(registry.pendingVersion(payeeId), 2);
        // the honest attester revokes the rogue one inside the timelock window (no explicit cancel)
        vm.prank(attester);
        registry.revokeAttester(rogue);
        // (absolute timestamps: via-IR may cache block.timestamp across vm.warp)
        uint256 t1 = vm.getBlockTimestamp() + TEST_TIMELOCK_SECS + 1;
        vm.warp(t1);
        vm.prank(rogue);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.activateRotation(payeeId);
        PayeeRegistry.Binding memory b = registry.getActiveBinding(payeeId);
        assertEq(b.version, 1);
        assertEq(b.payout, payout);
        // control: a rotation scheduled by a still-authorized attester does activate (state changes)
        address newPayout = makeAddr("newPayout");
        vm.prank(attester);
        registry.scheduleRotation(payeeId, newPayout, payee, 0, bytes32(0), bytes32(0), t1 + 30 days);
        vm.warp(t1 + TEST_TIMELOCK_SECS + 1);
        registry.activateRotation(payeeId);
        b = registry.getActiveBinding(payeeId);
        assertEq(b.version, 2);
        assertEq(b.payout, newPayout);
        assertEq(b.attester, attester);
    }

    // ── Fuzz: no unauthorized caller can ever create an attester ───────────
    function testFuzz_TR_REG_authorizeAttester_requiresAuthorizedCaller(address caller, address target) public {
        vm.assume(!registry.isAttester(caller));
        bool targetBefore = registry.isAttester(target);
        uint256 countBefore = registry.attesterCount();
        vm.prank(caller);
        vm.expectRevert(PayeeRegistry.AttesterUnauthorized.selector);
        registry.authorizeAttester(target);
        assertEq(registry.isAttester(target), targetBefore);
        assertEq(registry.attesterCount(), countBefore);
    }
}
