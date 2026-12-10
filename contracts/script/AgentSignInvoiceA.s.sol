// SPDX-License-Identifier: MIT
// PayeeLock — contracts/script/AgentSignInvoiceA.s.sol — Generates agent/fixtures/invoice-A.json
// for the LOCAL AGENT-DEMO chain (LOCAL TEST ONLY). Signs the EIP-712 invoice with the
// deterministic anvil default key (vm.sign, Foundry cheatcode). Original by Liena.

pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {PaymentRouter} from "../src/PaymentRouter.sol";

contract AgentSignInvoiceA is Script {
    address constant REGISTRY = 0xe7f1725E7734CE288F8367e1Bb143E90bb3F0512; // agent-demo registry (LOCAL)
    address constant ROUTER = 0x9fE46736679d2D9a65F0992F2272dE9f3c7fa6e0; // agent-demo router (LOCAL)
    address constant DEMO_PAYEE = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266; // anvil default account
    bytes32 constant PAYEE_ID = keccak256("payeelock-agent-demo-payee");
    uint256 constant PAYER_KEY = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80; // anvil default private key
    // Fixed far-future expiry (2100-01-01T00:00:00Z) — LOCAL FIXTURE ONLY. A relative expiry made the
    // committed fixtures time-dependent: they expired on 2026-11-24 and the negative cases C and E then
    // "passed" with ExpiredInvoice instead of InvalidSignature / InvoiceAlreadySettled. A fixed expiry
    // also makes the fixture (digest + RFC 6979 signature) byte-for-byte reproducible.
    uint256 constant FIXTURE_EXPIRY = 4102444800;

    function run() public {
        PayeeRegistry.Binding memory b = PayeeRegistry(REGISTRY).getActiveBinding(PAYEE_ID);
        PaymentRouter.Invoice memory invoice = PaymentRouter.Invoice({
            payeeId: PAYEE_ID,
            bindingVersion: b.version,
            payout: b.payout,
            token: PaymentRouter(ROUTER).USDT8(),
            amount: 2_500_000,
            payer: DEMO_PAYEE,
            invoiceRef: keccak256("payeelock-agent-demo-inv-A"),
            expiry: FIXTURE_EXPIRY,
            nonce: 9001
        });
        bytes32 digest = PaymentRouter(ROUTER).digestInvoice(invoice);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PAYER_KEY, digest);
        if (v <= 1) v += 27;
        bytes memory sig = abi.encodePacked(r, s, v);
        console.logString("INV_A_JSON_BEGIN");
        console.logString(jsonOf(invoice, sig));
        console.logString("INV_A_JSON_END");
    }

    function jsonOf(PaymentRouter.Invoice memory invoice, bytes memory sig) internal pure returns (string memory) {
        return string.concat(
            "{\"payeeId\":\"", vm.toString(invoice.payeeId), "\",\"bindingVersion\":", vm.toString(invoice.bindingVersion),
            ",\"payout\":\"", vm.toString(invoice.payout), "\",\"token\":\"", vm.toString(invoice.token),
            "\",\"amount\":", vm.toString(invoice.amount),
            ",\"payer\":\"", vm.toString(invoice.payer), "\",\"invoiceRef\":\"", vm.toString(invoice.invoiceRef),
            "\",\"expiry\":", vm.toString(invoice.expiry),
            ",\"nonce\":", vm.toString(invoice.nonce),
            ",\"signature\":\"", vm.toString(sig), "\"}"
        );
    }
}
