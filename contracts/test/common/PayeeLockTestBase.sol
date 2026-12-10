// SPDX-License-Identifier: MIT
// PayeeLockTestBase — shared fixture for PayeeLock Foundry tests (LOCAL TESTS).
// The on-chain tUSD8 is replaced by MockTUSDToken for local testability (prompt §16).

pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {PayeeRegistry} from "../../src/PayeeRegistry.sol";
import {PaymentRouter} from "../../src/PaymentRouter.sol";
import {MockTUSDToken} from "../fixtures/MockTUSDToken.sol";

contract PayeeLockTestBase is Test {
    // Test-specific timelock (LOCAL TESTS ONLY; production = 86400, prompt §6).
    uint256 constant TEST_TIMELOCK_SECS = 3600;

    PayeeRegistry internal registry;
    PaymentRouter internal router;
    MockTUSDToken internal token;

    address internal attester;
    address internal payee;
    address internal payout;
    address internal payer;
    address internal other;
    address internal agent;
    address internal owner;

    bytes32 internal payeeId;
    uint256 internal payeeKey;
    uint256 internal payerKey;

    function setUp() public virtual {
        token = new MockTUSDToken("tUSD8", "tUSD8");
        registry = new PayeeRegistry(TEST_TIMELOCK_SECS);
        router = new PaymentRouter(address(token), block.chainid, registry);

        (payee, payeeKey) = makeAddrAndKey("payee");
        (payer, payerKey) = makeAddrAndKey("payer");
        payout = makeAddr("payout");
        attester = makeAddr("attester");
        other = makeAddr("other");
        agent = makeAddr("agent");
        owner = makeAddr("owner");

        registry.authorizeAttester(attester);

        payeeId = keccak256("PayeeLock-T1-payee-A");

        // Attester registers the payee (prompt §5, §6).
        vm.prank(attester);
        uint256 validUntil = block.timestamp + 7 days;
        registry.registerPayee(
            payeeId,
            payout,
            payee,
            uint8(PayeeRegistry.Assurance.L0),
            keccak256("payee-name-commitment"),
            keccak256("evidence-ref-1"),
            0,
            validUntil
        );

        token.mint(payer, 10_000_000);
        token.mint(owner, 10_000_000);
        token.mint(other, 10_000_000);
    }

    // ── Invoice helpers ────────────────────────────────────────────────────

    function makeInvoice(
        address payer_,
        address payout_,
        uint256 amount_,
        uint256 validUntil_,
        uint256 nonce_
    ) internal view returns (PaymentRouter.Invoice memory invoice) {
        PayeeRegistry.Binding memory b = registry.getActiveBinding(payeeId);
        invoice = PaymentRouter.Invoice({
            payeeId: payeeId,
            bindingVersion: b.version,
            payout: payout_,
            token: address(token),
            amount: amount_,
            payer: payer_,
            invoiceRef: keccak256(abi.encodePacked(payer_, amount_, nonce_)),
            expiry: validUntil_,
            nonce: nonce_
        });
    }

    /// @dev Direct payer path: approve + payInvoice (§8). Tests that assert events
    /// must set vm.expectEmit AFTER approve (approve emits Approval).
    function settleDirect(PaymentRouter.Invoice memory invoice, bytes memory sig) internal {
        vm.startPrank(payer);
        token.approve(address(router), invoice.amount);
        vm.stopPrank();
        vm.prank(payer);
        router.payInvoice(invoice, sig);
    }

    /// @dev Authorized agent path: agent calls payFor (§8).
    function settleViaAgent(address owner_, PaymentRouter.Invoice memory invoice, bytes memory sig) internal {
        vm.prank(agent);
        router.payFor(owner_, invoice, sig);
    }

    /// @notice Sign an invoice with the given key (payee's EOA, prompt §9).
    function signInvoice(PaymentRouter.Invoice memory invoice, uint256 key)
        internal
        view
        returns (bytes memory sig)
    {
        bytes32 digest = router.digestInvoice(invoice);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        if (v <= 1) v += 27; // normalize v∈{0,1} → {27,28}
        return abi.encodePacked(r, s, v);
    }

    /// @notice Independent EIP-712 recomputation (cross-checks router.digestInvoice).
    function manualDigest(PaymentRouter.Invoice memory invoice) internal view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(
                keccak256(
                    "Invoice(bytes32 payeeId,uint256 bindingVersion,address payout,address token,uint256 amount,address payer,bytes32 invoiceRef,uint256 expiry,uint256 nonce)"
                ),
                invoice.payeeId,
                invoice.bindingVersion,
                invoice.payout,
                invoice.token,
                invoice.amount,
                invoice.payer,
                invoice.invoiceRef,
                invoice.expiry,
                invoice.nonce
            )
        );
        bytes32 domain = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256("PayeeLock"),
                keccak256("2"),
                block.chainid,
                address(router)
            )
        );
        return keccak256(abi.encodePacked(hex"1901", domain, structHash));
    }
}
