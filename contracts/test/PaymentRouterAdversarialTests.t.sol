// SPDX-License-Identifier: MIT
// PaymentRouterAdversarialTests — adversarial coverage (§7, §8, §10; prompt §7–§10).
// Originals by Liena.

pragma solidity ^0.8.28;

import {PayeeLockTestBase} from "./common/PayeeLockTestBase.sol";
import {PaymentRouter} from "../src/PaymentRouter.sol";

contract PaymentRouterAdversarialTests is PayeeLockTestBase {
    // ── X01: paused token → revert (§7 unexpected behavior) ─────────────────
    function test_X01_pausedToken_reverts() public {
        token.setPaused(true);
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 3001);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.prank(payer);
        vm.expectRevert();
        router.payInvoice(invoice, sig);
        token.setPaused(false);
    }

    // ── X02: blacklisted payer → revert ─────────────────────────────────────
    function test_X02_blacklistedPayer_reverts() public {
        token.blacklist(payer);
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 3002);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.prank(payer);
        vm.expectRevert();
        router.payInvoice(invoice, sig);
    }

    // ── X03: fee-on-transfer → router delta check rejects (§7 step 14) ─────
    function test_X03_feeOnTransfer_reverts() public {
        token.setFeeBps(500); // 5% fee: payer charged amount, router receives less
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 3003);
        bytes memory sig = signInvoice(invoice, payeeKey);
        vm.prank(payer);
        vm.expectRevert(); // insufficient balance / delta check
        router.payInvoice(invoice, sig);
        token.setFeeBps(0);
    }

    // ── X04: nonce collisions across invoices → distinct digests both settle ─
    function test_X04_nonceCollisions_distinctDigests() public {
        PaymentRouter.Invoice memory i1 = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 7777);
        PaymentRouter.Invoice memory i2 = makeInvoice(payer, payout, 3_000_000, block.timestamp + 1 days, 7777);
        assertNotEq(router.digestInvoice(i1), router.digestInvoice(i2));
        settleDirect(i1, signInvoice(i1, payeeKey));
        settleDirect(i2, signInvoice(i2, payeeKey));
        assertTrue(router.isSettled(router.digestInvoice(i1)));
        assertTrue(router.isSettled(router.digestInvoice(i2)));
    }

    // ── X05: two competing settlements of one invoice → second reverts ──────
    function test_X05_twoCompetingSettlements_rejected() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 3005);
        bytes memory sig = signInvoice(invoice, payeeKey);
        settleDirect(invoice, sig);
        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvoiceAlreadySettled.selector);
        router.payInvoice(invoice, sig);
    }

    // ── X07: reentrancy attempt → guard reverts; digest NOT settled ────────
    function test_X07_reentrancy_rejected() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 3007);
        bytes memory sig = signInvoice(invoice, payeeKey);
        // Token calls router.payInvoice(sameInvoice) reentrantly during transferFrom.
        token.setReentrantCall(address(router), invoice, sig);
        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(); // inner call reverts on the reentrancy guard
        router.payInvoice(invoice, sig);
        // Digest not settled: a normal payment succeeds afterwards.
        token.clearReentrantCall();
        settleDirect(invoice, sig);
        assertTrue(router.isSettled(router.digestInvoice(invoice)));
    }

    // ── X08: high-s signature → InvalidSignature (T10) ─────────────────────
    function test_X08_highSignature_rejected() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 1_000_000, block.timestamp + 1 days, 3008);
        bytes32 digest = router.digestInvoice(invoice);
        (, bytes32 r,) = vm.sign(payeeKey, digest);
        bytes memory badSig = abi.encodePacked(
            r, bytes32(0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A1), uint8(27)
        );
        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router.payInvoice(invoice, badSig);
    }

    // ── X09: zero/invalid signatures → InvalidSignature ────────────────────
    function test_X09_invalidSignatures_rejected() public {
        // Empty signature.
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 1_000_000, block.timestamp + 1 days, 3009);
        bytes memory emptySig = new bytes(0);
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router.payInvoice(invoice, emptySig);
        // Zero r/s.
        bytes memory zeroSig = abi.encodePacked(bytes32(0), bytes32(0), uint8(27));
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router.payInvoice(invoice, zeroSig);
        // Bad v.
        PaymentRouter.Invoice memory inv2 = makeInvoice(payer, payout, 1_000_000, block.timestamp + 1 days, 3010);
        (, bytes32 r2, bytes32 s2) = vm.sign(payeeKey, router.digestInvoice(inv2));
        bytes memory badV = abi.encodePacked(r2, s2, uint8(5));
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router.payInvoice(inv2, badV);
    }

    // ── X11: amount 0 / expired invoice → revert (§7 steps 3, 4) ───────────
    function test_X11_zeroAmountAndExpiredInvoice_rejected() public {
        // Zero amount
        PaymentRouter.Invoice memory zero = makeInvoice(payer, payout, 0, block.timestamp + 1 days, 3011);
        bytes memory zeroSig = signInvoice(zero, payeeKey);
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.ZeroAmount.selector);
        router.payInvoice(zero, zeroSig);
        // Expired invoice (warp past now so the expired expiry is positive).
        vm.warp(block.timestamp + 100);
        PaymentRouter.Invoice memory expired = makeInvoice(payer, payout, 2_500_000, block.timestamp - 10, 3012);
        bytes memory expiredSig = signInvoice(expired, payeeKey);
        vm.startPrank(payer);
        token.approve(address(router), expired.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.ExpiredInvoice.selector);
        router.payInvoice(expired, expiredSig);
        // Wrong token
        PaymentRouter.Invoice memory wrongToken = makeInvoice(payer, payout, 2_500_000, block.timestamp + 1 days, 3013);
        wrongToken.token = makeAddr("notTheToken");
        bytes memory wrongTokenSig = signInvoice(wrongToken, payeeKey);
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.UnsupportedToken.selector);
        router.payInvoice(wrongToken, wrongTokenSig);
    }
}
