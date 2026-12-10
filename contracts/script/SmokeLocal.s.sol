// SPDX-License-Identifier: MIT
// SmokeLocal — LOCAL-only end-to-end demo on anvil (MockTUSDToken, chain 31337).
// Demonstrates: valid direct payment + agent payment on the local mock chain,
// writes evidence JSON (evidence/LOCAL_SMOKE_20261122.json). For LOCAL TESTING ONLY (prompt §16).

pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {PaymentRouter} from "../src/PaymentRouter.sol";
import {MockTUSDToken} from "../test/fixtures/MockTUSDToken.sol";

contract SmokeLocal is Script {
    function run() public {
        // ── Deploy ──────────────────────────────────────────────────────────
        MockTUSDToken token = new MockTUSDToken("tUSD8", "tUSD8");
        PayeeRegistry registry = new PayeeRegistry(3600); // LOCAL TEST timelock (§6)
        PaymentRouter router = new PaymentRouter(address(token), block.chainid, registry);
        console.logString("=== PayeeLock LOCAL SMOKE (mock chain) ===");
        console.logString("chainId:");
        console.logString(vm.toString(block.chainid));
        console.logString("registry:");
        console.logString(vm.toString(address(registry)));
        console.logString("router:");
        console.logString(vm.toString(address(router)));
        console.logString("token:");
        console.logString(vm.toString(address(token)));

        // ── Wallets (deterministic) ─────────────────────────────────────────
        uint256 payeeKey = uint256(keccak256("smoke-payee-key"));
        uint256 payerKey = uint256(keccak256("smoke-payer-key"));
        uint256 ownerKey = uint256(keccak256("smoke-owner-key"));
        uint256 agentKey = uint256(keccak256("smoke-agent-key"));
        address payee = vm.addr(payeeKey);
        address payer = vm.addr(payerKey);
        address owner = vm.addr(ownerKey);
        address agent = vm.addr(agentKey);
        address payout = vm.addr(uint256(keccak256("smoke-payout-key")));
        address attester = vm.addr(uint256(keccak256("smoke-attester-key")));

        // ── Register payee (§5) ─────────────────────────────────────────────
        bytes32 payeeId = keccak256("smoke-payee-Aevum-local");
        // The script contract deployed the registry, so it is the bootstrapped initial attester and
        // is the only account that can authorize the designated attester (no self-authorization).
        registry.authorizeAttester(attester);
        vm.prank(attester);
        uint256 v1 = registry.registerPayee(
            payeeId, payout, payee, uint8(PayeeRegistry.Assurance.L0),
            keccak256("smoke-name-commitment"), keccak256("smoke-evidence-ref"), 0, block.timestamp + 7 days
        );
        console.logString("registered payee version:");
        console.logString(vm.toString(v1));

        // ── Fund + approve ──────────────────────────────────────────────────
        token.mint(payer, 10_000_000);
        token.mint(owner, 10_000_000);
        vm.startPrank(payer);
        token.approve(address(router), 5_000_000);
        vm.stopPrank();

        // ── Direct payment: 2_500_000 tUSD8 (§7, INV-C3) ────────────────────
        PaymentRouter.Invoice memory invoice = PaymentRouter.Invoice({
            payeeId: payeeId,
            bindingVersion: v1,
            payout: payout,
            token: address(token),
            amount: 2_500_000,
            payer: payer,
            invoiceRef: keccak256("smoke-inv-A"),
            expiry: block.timestamp + 1 days,
            nonce: 9001
        });
        bytes32 digest = router.digestInvoice(invoice);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(payeeKey, digest);
        if (v <= 1) v += 27;
        bytes memory sig = abi.encodePacked(r, s, v);
        vm.startPrank(payer);
        router.payInvoice(invoice, sig);
        vm.stopPrank();
        require(router.isSettled(digest), "smoke: direct payment did not settle");
        console.logString("direct payment digest:");
        console.logString(vm.toString(digest));
        console.logString("router balance after direct:");
        console.logString(vm.toString(token.balanceOf(address(router))));
        console.logString("payout balance after direct:");
        console.logString(vm.toString(token.balanceOf(payout)));

        // ── Agent payment: owner → agent, 1_500_000 tUSD8 (§8, INV-C5) ─────
        vm.startPrank(owner);
        token.approve(address(router), 5_000_000);
        router.grantAgent(agent, 2_500_000, 2_500_000, 1 days, block.timestamp + 30 days, payeeId, 0);
        vm.stopPrank();
        PaymentRouter.Invoice memory inv2 = PaymentRouter.Invoice({
            payeeId: payeeId,
            bindingVersion: v1,
            payout: payout,
            token: address(token),
            amount: 1_500_000,
            payer: owner,
            invoiceRef: keccak256("smoke-inv-B"),
            expiry: block.timestamp + 1 days,
            nonce: 9002
        });
        bytes32 digest2 = router.digestInvoice(inv2);
        (uint8 v2, bytes32 r2, bytes32 s2) = vm.sign(payeeKey, digest2);
        if (v2 <= 1) v2 += 27;
        bytes memory sig2 = abi.encodePacked(r2, s2, v2);
        vm.prank(agent);
        router.payFor(owner, inv2, sig2);
        require(router.isSettled(digest2), "smoke: agent payment did not settle");
        console.logString("agent payment digest:");
        console.logString(vm.toString(digest2));
        console.logString("router balance after agent:");
        console.logString(vm.toString(token.balanceOf(address(router))));

        // ── Evidence JSON (§16) ─────────────────────────────────────────────
        string memory evidence = string(abi.encodePacked(
            "{\"chainId\":",
            vm.toString(block.chainid),
            ",\"registry\":\"",
            addrToStr(address(registry)),
            "\",\"router\":\"",
            addrToStr(address(router)),
            "\",\"token\":\"",
            addrToStr(address(token)),
            "\",\"direct\":{\"invoiceRef\":\"",
            vm.toString(invoice.invoiceRef),
            "\",\"digest\":\"",
            vm.toString(digest),
            "\",\"amount\":2500000,\"settled\":",
            router.isSettled(digest) ? "true" : "false",
            ",\"commitment\":\"",
            vm.toString(router.settlementCommitment(digest)),
            "\"},\"agent\":{\"invoiceRef\":\"",
            vm.toString(inv2.invoiceRef),
            "\",\"digest\":\"",
            vm.toString(digest2),
            "\",\"amount\":1500000,\"settled\":",
            router.isSettled(digest2) ? "true" : "false",
            "}}"
        ));
        // Evidence JSON is printed via console.logString markers; the shell wrapper
        // (scripts/smoke-local.sh) extracts it to evidence/LOCAL_SMOKE_<ts>.json.
        console.logString("SMOKE_EVIDENCE_JSON_BEGIN");
        console.logString(evidence);
        console.logString("SMOKE_EVIDENCE_JSON_END");
    }

    function addrToStr(address a) internal pure returns (string memory) {
        bytes memory chars = "0123456789abcdef";
        bytes memory out = new bytes(42);
        out[0] = bytes1(0x30); // '0'
        out[1] = bytes1(0x78); // 'x'
        for (uint256 i = 0; i < 40; ++i) {
            uint8 nibble = uint8((uint256(uint160(a)) >> (4 * (39 - i))) & 0xf);
            out[i + 2] = chars[nibble];
        }
        return string(out);
    }
}
