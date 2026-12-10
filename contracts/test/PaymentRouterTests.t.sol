// SPDX-License-Identifier: MIT
// PaymentRouterTests — PaymentRouter tests (Aevum Builder Challenge #1 §7–§8, prompt §7–§10).
// Router originals by Liena.

pragma solidity ^0.8.28;

import {PayeeLockTestBase} from "./common/PayeeLockTestBase.sol";
import {PaymentRouter} from "../src/PaymentRouter.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {MockTUSDToken} from "./fixtures/MockTUSDToken.sol";

contract PaymentRouterTests is PayeeLockTestBase {
    // ── Helpers ─────────────────────────────────────────────────────────────

    /// @dev Expected settlement commitment (same formula as router).
    function commitment(PaymentRouter.Invoice memory invoice, bytes32 digest) internal pure returns (bytes32) {
        return keccak256(abi.encode(digest, invoice.payeeId, invoice.bindingVersion, invoice.payout, invoice.token, invoice.amount, invoice.payer));
    }

    // ── T01: valid payment, exact amount (prompt §7) ───────────────────────
    function test_T01_validPayment_exactAmount() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1001);
        bytes memory sig = signInvoice(invoice, payeeKey);

        // Cross-check: router digest == manual digest (prompt §9).
        assertEq(router.digestInvoice(invoice), manualDigest(invoice));

        bytes32 digest = router.digestInvoice(invoice);
        bytes32 comm = commitment(invoice, digest);
        uint256 routerBefore = token.balanceOf(address(router));
        uint256 payerBefore = token.balanceOf(payer);
        uint256 payoutBefore = token.balanceOf(payout);

        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.expectEmit(true, true, true, true, address(router));
        emit PaymentRouter.PaymentSettled(
            digest, payeeId, payout, payer, address(token), invoice.amount, invoice.bindingVersion, attester, block.timestamp, comm
        );
        vm.prank(payer);
        router.payInvoice(invoice, sig);

        // INV-C4: settled.
        assertTrue(router.isSettled(digest));
        assertEq(router.settlementCommitment(digest), comm);
        // INV-C1: router balance unchanged.
        assertEq(token.balanceOf(address(router)), routerBefore);
        // INV-C3: exact transfer.
        assertEq(token.balanceOf(payer), payerBefore - invoice.amount);
        assertEq(token.balanceOf(payout), payoutBefore + invoice.amount);
        // EIP-712 domain cross-check (prompt §9).
        (, string memory name, string memory version, uint256 chainId, address verifyingContract, , ) = PaymentRouter(router).eip712Domain();
        assertEq(name, "PayeeLock");
        assertEq(version, "2");
        assertEq(chainId, block.chainid);
        assertEq(verifyingContract, address(router));
    }

    // ── T02: payout rejected when it doesn't match the attested binding ─────
    function test_T02_payoutMismatch_rejected() public {
        address lookalike = makeAddr("lookalike");
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, lookalike, 2_500_000, block.timestamp + 1 days, 1002);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.PayoutMismatch.selector);
        router.payInvoice(invoice, sig);
    }

    // ── T03: tampered invoice rejected (prompt §9) ──────────────────────────
    function test_T03_tamperedInvoice_rejected() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1003);
        bytes memory sig = signInvoice(invoice, payeeKey);
        // Tamper amount AFTER signing.
        PaymentRouter.Invoice memory tampered = invoice;
        tampered.amount = 3_000_000;
        vm.startPrank(payer);
        token.approve(address(router), tampered.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router.payInvoice(tampered, sig);
        // Tamper: change payeeId.
        PaymentRouter.Invoice memory tampered2 = invoice;
        tampered2.payeeId = keccak256("someone-else");
        vm.startPrank(payer);
        token.approve(address(router), tampered2.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PayeeRegistry.PayeeNotRegistered.selector);
        router.payInvoice(tampered2, sig);
        // Wrong signer (not the registered payee signer).
        (address notThePayee, uint256 otherKey) = makeAddrAndKey("notThePayee");
        assertNotEq(notThePayee, payee);
        PaymentRouter.Invoice memory inv3 = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1004);
        bytes memory sig3 = signInvoice(inv3, otherKey);
        vm.startPrank(payer);
        token.approve(address(router), inv3.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router.payInvoice(inv3, sig3);
    }

    // ── T04: invoice replay rejected ────────────────────────────────────────
    function test_T04_invoiceReplay_rejected() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1005);
        bytes memory sig = signInvoice(invoice, payeeKey);
        settleDirect(invoice, sig);
        // Second execution with same digest reverts (INV-C4).
        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvoiceAlreadySettled.selector);
        router.payInvoice(invoice, sig);
    }

    // ── T05: cross-chain + cross-router signatures rejected ─────────────────
    function test_T05_crossChainAndCrossRouter_rejected() public {
        // Cross-chain: second router on another chain.
        PaymentRouter router2 = new PaymentRouter(address(token), block.chainid + 1, registry);
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1006);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.startPrank(payer);
        token.approve(address(router2), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.WrongChain.selector);
        router2.payInvoice(invoice, sig);
        // Cross-router, same chain: digest differs (verifyingContract = router) → signature mismatch.
        PaymentRouter router3 = new PaymentRouter(address(token), block.chainid, registry);
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router3.payInvoice(invoice, sig);
    }

    // ── T06: expired binding rejected ──────────────────────────────────────
    function test_T06_expiredBinding_rejected() public {
        uint256 futureExpiry = block.timestamp + 8 days;
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, futureExpiry, 1007);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.warp(block.timestamp + 7 days + 1); // beyond fixture validUntil (+7 days)
        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.BindingInactive.selector);
        router.payInvoice(invoice, sig);
    }

    // ── T11: old-binding invoice settles pre-activation (§6) ────────────────
    function test_T11_oldBindingInvoice_beforeActivation() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1008);
        bytes memory sig = signInvoice(invoice, payeeKey);
        // Schedule rotation; old binding remains active and old invoices settle to original payout.
        vm.prank(attester);
        registry.scheduleRotation(payeeId, makeAddr("newPayout"), makeAddr("newSigner"), 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        assertTrue(router.isSettled(router.digestInvoice(invoice)) == false);
        settleDirect(invoice, sig);
        assertTrue(router.isSettled(router.digestInvoice(invoice)));
    }

    // ── T12: old-binding invoice rejected after activation (§6) ─────────────
    function test_T12_oldBindingInvoice_afterActivation_rejected() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1009);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.prank(attester);
        registry.scheduleRotation(payeeId, makeAddr("newPayout2"), makeAddr("newSigner2"), 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        vm.warp(block.timestamp + PayeeLockTestBase.TEST_TIMELOCK_SECS + 1);
        vm.prank(attester);
        registry.activateRotation(payeeId);
        // Old-version invoice now rejects (binding version mismatch).
        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.BindingVersionMismatch.selector);
        router.payInvoice(invoice, sig);
    }

    // ── T13: cancelled rotation leaves old binding active (§6) ─────────────
    function test_T13_cancelledRotation_oldBindingStillSettles() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1010);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.prank(attester);
        registry.scheduleRotation(payeeId, makeAddr("np3"), makeAddr("ns3"), 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        vm.prank(attester);
        registry.cancelScheduledRotation(payeeId);
        vm.warp(block.timestamp + PayeeLockTestBase.TEST_TIMELOCK_SECS + 1);
        // Old invoice settles after cancellation (binding still active).
        settleDirect(invoice, sig);
        assertTrue(router.isSettled(router.digestInvoice(invoice)));
    }

    // ── T14: rotated signer rejects old signature (§6) ─────────────────────
    function test_T14_rotatedSigner_rejectsOldSignature() public {
        (address newSigner, uint256 newSignerKey) = makeAddrAndKey("newSigner");
        assertNotEq(newSigner, payee); // distinct signer from the old signer
        vm.prank(attester);
        registry.scheduleRotation(payeeId, makeAddr("np4"), newSigner, 0, bytes32(0), bytes32(0), block.timestamp + 30 days);
        vm.warp(block.timestamp + TEST_TIMELOCK_SECS + 1);
        vm.prank(attester);
        registry.activateRotation(payeeId);
        // Old-signer invoice rejects: after rotation the bound payout changed → PayoutMismatch (§7 step 8).
        PaymentRouter.Invoice memory oldInvoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1011);
        bytes memory oldSig = signInvoice(oldInvoice, payeeKey);
        vm.startPrank(payer);
        token.approve(address(router), oldInvoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.PayoutMismatch.selector);
        router.payInvoice(oldInvoice, oldSig);
        // A new-signer invoice bound to the rotated payout settles.
        address rotatedPayout = registry.getActiveBinding(payeeId).payout;
        PaymentRouter.Invoice memory newInvoice = makeInvoice(payer, rotatedPayout, 2_500_000, block.timestamp + 1 days, 1012);
        bytes memory newSig = signInvoice(newInvoice, newSignerKey);
        settleDirect(newInvoice, newSig);
        assertTrue(router.isSettled(router.digestInvoice(newInvoice)));
    }

    // ── T15: invoice payout mismatch rejected ───────────────────────────────
    function test_T15_invoicePayoutMismatch_rejected() public {
        address evil = makeAddr("evilPayout");
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1013);
        PaymentRouter.Invoice memory tampered = invoice;
        tampered.payout = evil;
        // Sign a tampered invoice (signature is for tampered digest — different from binding anyway).
        bytes memory sig = signInvoice(tampered, payeeKey);
        vm.startPrank(payer);
        token.approve(address(router), tampered.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.PayoutMismatch.selector);
        router.payInvoice(tampered, sig);
    }

    // ── T15b: zero and router-as-payee rejected (MVP, §7) ──────────────────
    function test_T15b_zeroPayout_and_routerPayout_rejected() public {
        PaymentRouter.Invoice memory zero = makeInvoice(payer, address(0), 2_500_000, block.timestamp + 1 days, 1014);
        bytes memory sig0 = signInvoice(zero, payeeKey);
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.PayoutZero.selector);
        router.payInvoice(zero, sig0);
        PaymentRouter.Invoice memory rp = makeInvoice(payer, address(router), 2_500_000, block.timestamp + 1 days, 1015);
        bytes memory sigR = signInvoice(rp, payeeKey);
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.PayoutIsRouter.selector);
        router.payInvoice(rp, sigR);
    }

    // ── T19: direct token donation to router is inert (§10, §7) ────────────
    function test_T19_donationToRouter_inert() public {
        uint256 donation = 1_000_000;
        token.mint(address(router), donation);
        assertEq(token.balanceOf(address(router)), donation);
        // A valid settlement still leaves router balance unchanged (INV-C1).
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 1016);
        bytes memory sig = signInvoice(invoice, payeeKey);
        settleDirect(invoice, sig);
        assertEq(token.balanceOf(address(router)), donation);
        assertTrue(router.isSettled(router.digestInvoice(invoice)));
    }

    // ── T09: prompt-injected unauthorized payee rejected (§13) ─────────────
    function test_T09_promptInjectedUnauthorizedPayee_rejected() public {
        address evil = makeAddr("injectedAgentTarget");
        // Grant to the agent so grant checks pass and the router reaches the payee checks.
        vm.startPrank(owner);
        token.approve(address(router), 10_000_000);
        router.grantAgent(agent, 10_000_000, 10_000_000, 1 days, block.timestamp + 30 days, bytes32(0), 0);
        vm.stopPrank();
        // 1) Unregistered payee → PayeeNotRegistered (grant ok, but no binding).
        PaymentRouter.Invoice memory bad = makeInvoice(owner, evil, 2_500_000, block.timestamp + 1 days, 1017);
        bad.payeeId = keccak256("injected-payee");
        vm.prank(agent);
        vm.expectRevert(PayeeRegistry.PayeeNotRegistered.selector);
        router.payFor(owner, bad, hex"");
        // 2) Bound payout replaced by look-alike, signed by the legitimate payee → PayoutMismatch.
        PaymentRouter.Invoice memory toEvil = makeInvoice(owner, evil, 2_500_000, block.timestamp + 1 days, 1018);
        bytes memory sigToEvil = signInvoice(toEvil, payeeKey);
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.PayoutMismatch.selector);
        router.payFor(owner, toEvil, sigToEvil);
        // 3) Invoice signed by an unauthorized signer (evil key) → InvalidSignature.
        (address evilKeyHolder, uint256 evilKey) = makeAddrAndKey("evil");
        vm.label(evilKeyHolder, "evil");
        PaymentRouter.Invoice memory evilSigned = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 1019);
        bytes memory evilSig = signInvoice(evilSigned, evilKey);
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router.payFor(owner, evilSigned, evilSig);
    }

    // ── T20: agent permission controls (§8) ─────────────────────────────────

    // T20a: unapproved agent
    function test_T20a_unapprovedAgent_rejected() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2001);
        bytes memory sig = signInvoice(invoice, payeeKey);
        // owner approves allowance; agent not granted
        vm.startPrank(owner);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.NoActiveGrant.selector);
        router.payFor(owner, invoice, sig);
    }

    // T20b: revoked grant
    function test_T20b_revokedGrant_rejected() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2002);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.startPrank(owner);
        token.approve(address(router), invoice.amount);
        router.grantAgent(agent, 10_000_000, 10_000_000, 1 days, block.timestamp + 30 days, bytes32(0), 0);
        vm.stopPrank();
        vm.prank(owner);
        router.revokeAgentGrant(agent);
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.GrantAlreadyRevoked.selector);
        router.payFor(owner, invoice, sig);
    }

    // T20c: zero allowance
    function test_T20c_zeroAllowance_rejected() public {
        // No approval from owner at all → transferFrom reverts (owner allowance zero).
        PaymentRouter.Invoice memory invoice = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2003);
        bytes memory sig = signInvoice(invoice, payeeKey);
        assertEq(token.allowance(owner, address(router)), 0);
        vm.prank(owner);
        router.grantAgent(agent, 10_000_000, 10_000_000, 1 days, block.timestamp + 30 days, bytes32(0), 0);
        vm.prank(agent);
        vm.expectRevert(); // InsufficientAllowance from token (owner has no approval)
        router.payFor(owner, invoice, sig);
    }

    // T20d: per-invoice cap
    function test_T20d_perInvoiceCap_enforced() public {
        vm.startPrank(owner);
        token.approve(address(router), 10_000_000);
        router.grantAgent(agent, 2_000_000, 10_000_000, 1 days, block.timestamp + 30 days, bytes32(0), 0);
        vm.stopPrank();
        PaymentRouter.Invoice memory ok = makeInvoice(owner, payout, 2_000_000, block.timestamp + 1 days, 2004);
        settleViaAgent(owner, ok, signInvoice(ok, payeeKey));
        assertTrue(router.isSettled(router.digestInvoice(ok)));
        PaymentRouter.Invoice memory over = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2005);
        bytes memory overSig = signInvoice(over, payeeKey);
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.ExceedsPerInvoiceCap.selector);
        router.payFor(owner, over, overSig);
    }

    // T20e: period boundary spending (approximation documented in KNOWN_LIMITATIONS.md)
    function test_T20e_periodBoundarySpending() public {
        uint256 periodSecs = 2 hours;
        vm.startPrank(owner);
        token.approve(address(router), 10_000_000);
        router.grantAgent(agent, 2_500_000, 2_500_000, periodSecs, block.timestamp + 30 days, bytes32(0), 0);
        vm.stopPrank();
        PaymentRouter.Invoice memory i1 = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2006);
        settleViaAgent(owner, i1, signInvoice(i1, payeeKey));
        assertTrue(router.isSettled(router.digestInvoice(i1)));
        // At the boundary, a fresh window starts and the agent can spend again (lazy reset).
        vm.warp(block.timestamp + periodSecs);
        PaymentRouter.Invoice memory i2 = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2007);
        settleViaAgent(owner, i2, signInvoice(i2, payeeKey));
        assertTrue(router.isSettled(router.digestInvoice(i2)));
    }

    // T20f: payeeScope out of scope
    function test_T20f_payeeScope_enforced() public {
        (address otherPayee, uint256 otherPayeeKey) = makeAddrAndKey("otherPayee");
        address payoutB = makeAddr("payoutB");
        vm.prank(attester);
        registry.registerPayee(keccak256("payeeB"), payoutB, otherPayee, uint8(PayeeRegistry.Assurance.L0), bytes32(0), bytes32(0), 0, block.timestamp + 7 days);
        // Grant scoped to the fixture payeeId; invoice for the OTHER payee → PayeeOutOfScope.
        vm.startPrank(owner);
        token.approve(address(router), 10_000_000);
        router.grantAgent(agent, 2_500_000, 10_000_000, 1 days, block.timestamp + 30 days, payeeId, 0);
        vm.stopPrank();
        // Build invoice against payeeB binding (signer = otherPayee).
        PayeeRegistry.Binding memory bB = registry.getActiveBinding(keccak256("payeeB"));
        PaymentRouter.Invoice memory bad = PaymentRouter.Invoice({
            payeeId: keccak256("payeeB"),
            bindingVersion: bB.version,
            payout: payoutB,
            token: address(token),
            amount: 2_500_000,
            payer: owner,
            invoiceRef: keccak256("inv-2008"),
            expiry: block.timestamp + 1 days,
            nonce: 2008
        });
        bytes memory badSig = signInvoice(bad, otherPayeeKey);
        // Scope check (step 11) fires before transferFrom; valid signature for the out-of-scope payee.
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.PayeeOutOfScope.selector);
        router.payFor(owner, bad, badSig);
    }

    // T20g: minimum assurance enforced
    function test_T20g_minAssurance_enforced() public {
        // Fixture binding is L0; grant requires L1.
        PaymentRouter.Invoice memory invoice = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2009);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.startPrank(owner);
        token.approve(address(router), 10_000_000);
        router.grantAgent(agent, 2_500_000, 10_000_000, 1 days, block.timestamp + 30 days, bytes32(0), uint8(PayeeRegistry.Assurance.L1));
        vm.stopPrank();
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.InsufficientAssurance.selector);
        router.payFor(owner, invoice, sig);
    }

    // T20h: grant expiry enforced
    function test_T20h_grantExpiry_enforced() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2010);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.startPrank(owner);
        token.approve(address(router), 10_000_000);
        router.grantAgent(agent, 2_500_000, 10_000_000, 1 days, block.timestamp + 30 days, bytes32(0), 0);
        vm.stopPrank();
        vm.warp(block.timestamp + 31 days);
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.GrantExpired.selector);
        router.payFor(owner, invoice, sig);
    }

    // T20i: agent grant changed mid-flight
    function test_T20i_agentGrantChangedMidFlight_enforced() public {
        vm.startPrank(owner);
        token.approve(address(router), 10_000_000);
        router.grantAgent(agent, 2_500_000, 10_000_000, 1 days, block.timestamp + 30 days, bytes32(0), 0);
        vm.stopPrank();
        PaymentRouter.Invoice memory i1 = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2011);
        settleViaAgent(owner, i1, signInvoice(i1, payeeKey));
        // Re-grant with a smaller per-invoice cap — subsequent payments revert.
        vm.prank(owner);
        router.grantAgent(agent, 1_000_000, 10_000_000, 1 days, block.timestamp + 30 days, bytes32(0), 0);
        PaymentRouter.Invoice memory i2 = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2012);
        bytes memory i2Sig = signInvoice(i2, payeeKey);
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.ExceedsPerInvoiceCap.selector);
        router.payFor(owner, i2, i2Sig);
    }

    // T20j: owner allowance constraint
    function test_T20j_ownerAllowanceConstraint_enforced() public {
        // Owner sets allowance on router that is less than the invoice amount.
        PaymentRouter.Invoice memory invoice = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2013);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.startPrank(owner);
        token.approve(address(router), 1_000); // allowance covers only 1_000
        router.grantAgent(agent, 10_000_000, 10_000_000, 1 days, block.timestamp + 30 days, bytes32(0), 0);
        vm.stopPrank();
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.OwnerAllowanceInsufficient.selector);
        router.payFor(owner, invoice, sig);
    }

    // ── Successful agent payment (§8) ──────────────────────────────────────
    function test_agentPayment_success() public {
        vm.startPrank(owner);
        token.approve(address(router), 10_000_000);
        router.grantAgent(agent, 10_000_000, 10_000_000, 1 days, block.timestamp + 30 days, payeeId, uint8(PayeeRegistry.Assurance.L0));
        vm.stopPrank();
        PaymentRouter.Invoice memory invoice = makeInvoice(owner, payout, 2_500_000, block.timestamp + 1 days, 2014);
        settleViaAgent(owner, invoice, signInvoice(invoice, payeeKey));
        assertTrue(router.isSettled(router.digestInvoice(invoice)));
        assertEq(token.balanceOf(payout), 2_500_000);
    }
}
