// SPDX-License-Identifier: MIT
// PayeeLockInvariants — invariants: INV-C1..C5 (Aevum Builder Challenge #1 prompt §14).
// Originals by Liena.

pragma solidity ^0.8.28;

import {PayeeLockTestBase} from "./common/PayeeLockTestBase.sol";
import {PaymentRouter} from "../src/PaymentRouter.sol";

/// @title INV-C1..INV-C5 — proofs of the updated invariants (prompt §14).
/// NOTE: Invariant tests run sequentially per test function; each uses fresh invoices.
contract PayeeLockInvariants is PayeeLockTestBase {
    uint256 private _c1Nonce;

    // INV-C1: A valid settlement transfers the exact value required and leaves the
    // router's tUSD8 balance unchanged (net). (§14 INV-C1)
    function test_INV_C1_routerBalanceUnchangedDuringSettlement() public {
        // With a donation present.
        token.mint(address(router), 1_000_000);
        PaymentRouter.Invoice memory invoice = makeInvoice(
            payer, payout, 2_500_000, block.timestamp + 1 days, 50_001 + _c1Nonce
        );
        bytes memory sig = signInvoice(invoice, payeeKey);
        uint256 before = token.balanceOf(address(router));
        settleDirect(invoice, sig);
        assertEq(token.balanceOf(address(router)), before, "INV-C1 violated: router balance changed during settlement");
        _c1Nonce++;
    }

    // INV-C2: Donations to the router are inert and cannot be withdrawn through
    // router operations (§14 INV-C2).
    function test_INV_C2_donationsInert() public {
        uint256 donation = 5_000_000;
        token.mint(address(router), donation);
        uint256 before = token.balanceOf(address(router));
        PaymentRouter.Invoice memory i1 = makeInvoice(payer, payout, 1_000_000, block.timestamp + 1 days, 50_101);
        settleDirect(i1, signInvoice(i1, payeeKey));
        PaymentRouter.Invoice memory i2 = makeInvoice(payer, payout, 1_000_000, block.timestamp + 1 days, 50_102);
        settleDirect(i2, signInvoice(i2, payeeKey));
        assertEq(token.balanceOf(address(router)), before, "INV-C2 violated: donation moved via router operations");
    }

    // INV-C3: A completed payment transfers the exact value required by the invoice
    // (payer -amount, payout +amount) (§14 INV-C3).
    function test_INV_C3_exactTransfer() public {
        uint256 amount = 3_333_333;
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, amount, block.timestamp + 1 days, 50_201);
        uint256 payoutBefore = token.balanceOf(payout);
        uint256 payerBefore = token.balanceOf(payer);
        settleDirect(invoice, signInvoice(invoice, payeeKey));
        assertEq(token.balanceOf(payout), payoutBefore + amount, "INV-C3: payout balance delta != invoice amount");
        assertEq(token.balanceOf(payer), payerBefore - amount, "INV-C3: payer balance delta != invoice amount");
    }

    // INV-C4: An invoice digest can settle at most once (§14 INV-C4).
    function test_INV_C4_digestSettlesOnce() public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 1_000_000, block.timestamp + 1 days, 50_301);
        bytes memory sig = signInvoice(invoice, payeeKey);
        settleDirect(invoice, sig);
        assertTrue(router.isSettled(router.digestInvoice(invoice)));
        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvoiceAlreadySettled.selector);
        router.payInvoice(invoice, sig);
    }

    // INV-C5: Agent spending stays within configured period limits (§14 INV-C5).
    function test_INV_C5_agentSpendingWithinPeriodLimits() public {
        uint256 periodCap = 3_000_000;
        uint256 perInvoiceCap = 1_000_000;
        vm.startPrank(owner);
        token.approve(address(router), 10_000_000);
        router.grantAgent(agent, perInvoiceCap, periodCap, 1 days, block.timestamp + 30 days, bytes32(0), 0);
        vm.stopPrank();
        // Spend up to the period cap — allowed.
        for (uint256 i = 0; i < 3; ++i) {
            PaymentRouter.Invoice memory inv = makeInvoice(owner, payout, perInvoiceCap, block.timestamp + 1 days, 60_000 + i);
            settleViaAgent(owner, inv, signInvoice(inv, payeeKey));
            assertTrue(router.isSettled(router.digestInvoice(inv)));
        }
        // A further spend over the period cap reverts.
        PaymentRouter.Invoice memory over = makeInvoice(owner, payout, 1, block.timestamp + 1 days, 60_100);
        bytes memory overSig = signInvoice(over, payeeKey);
        vm.prank(agent);
        vm.expectRevert(PaymentRouter.ExceedsPeriodCap.selector);
        router.payFor(owner, over, overSig);
    }
}
