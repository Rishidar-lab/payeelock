// SPDX-License-Identifier: MIT
// PaymentRouterFuzzTests — fuzz coverage (§14 T10 + §9 + INV-C1). Originals by Liena.

pragma solidity ^0.8.28;

import {PayeeLockTestBase} from "./common/PayeeLockTestBase.sol";
import {PaymentRouter} from "../src/PaymentRouter.sol";

contract PaymentRouterFuzzTests is PayeeLockTestBase {
    /// Fuzzed valid direct payment: INV-C1 + settlement records (§10, INV-C1/C3).
    function testFuzz_validPayment(uint256 amountF, uint256 nonceF) public {
        amountF = amountF % 9_000_000 + 1_000_000; // [1M, 10M)
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, amountF, block.timestamp + 1 days, nonceF);
        uint256 routerBefore = token.balanceOf(address(router));
        settleDirect(invoice, signInvoice(invoice, payeeKey));
        assertTrue(router.isSettled(router.digestInvoice(invoice)));
        assertEq(token.balanceOf(address(router)), routerBefore, "fuzz INV-C1 violated");
    }

    /// Fuzzed EIP-712 digest recomputation: router.digestInvoice == manualDigest (§9).
    function testFuzz_digestMatchesManual(
        bytes32 payeeIdF,
        uint256 bindingVersionF,
        address payoutF,
        address tokenF,
        uint256 amountF,
        address payerF,
        bytes32 invoiceRefF,
        uint256 expiryF,
        uint256 nonceF
    ) public view {
        PaymentRouter.Invoice memory invoice = PaymentRouter.Invoice({
            payeeId: payeeIdF,
            bindingVersion: bindingVersionF,
            payout: payoutF,
            token: tokenF,
            amount: amountF,
            payer: payerF,
            invoiceRef: invoiceRefF,
            expiry: expiryF,
            nonce: nonceF
        });
        assertEq(router.digestInvoice(invoice), manualDigest(invoice));
    }

    /// Fuzzed high-s signatures are rejected (§10, T10).
    function testFuzz_highSRejected(uint256 sFuzz) public {
        if (sFuzz <= 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) return;
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 1_000_000, block.timestamp + 1 days, 4_001);
        bytes32 digest = router.digestInvoice(invoice);
        (, bytes32 r,) = vm.sign(payeeKey, digest);
        bytes memory badSig = abi.encodePacked(r, bytes32(sFuzz), uint8(27));
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router.payInvoice(invoice, badSig);
    }

    /// Zero/invalid recovered addresses are rejected (§10).
    function testFuzz_zeroRecoveryRejected(uint256 junk) public {
        PaymentRouter.Invoice memory invoice = makeInvoice(payer, payout, 1_000_000, block.timestamp + 1 days, 4_002 + (junk % 7));
        bytes memory zeroSig = abi.encodePacked(bytes32(0), bytes32(0), uint8(27));
        vm.prank(payer);
        vm.expectRevert(PaymentRouter.InvalidSignature.selector);
        router.payInvoice(invoice, zeroSig);
    }
}
