// SPDX-License-Identifier: MIT
// PayeeLock — AgentDemoLocal.s.sol — Deploys the LOCAL AGENT-DEMO chain state (prompt §13, LOCAL TEST ONLY).
// Deploys registry + router + mock token (deployer = initial attester), and registers
// the demonstration payee binding (payee == attester == anvil default account). Original by Liena.

pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {PaymentRouter} from "../src/PaymentRouter.sol";
import {MockTUSDToken} from "../test/fixtures/MockTUSDToken.sol";

contract AgentDemoLocal is Script {
    address constant DEMO_PAYOUT = 0x2101aC94d6D6dC571D98Ecad7f16766abECbAE4f; // vm.addr(keccak256("smoke-payout-key"))
    address constant DEMO_PAYEE = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266; // anvil default account (attester + payee + signer)
    bytes32 constant DEMO_PAYEE_ID = keccak256("payeelock-agent-demo-payee");

    function run() public {
        vm.startBroadcast();
        MockTUSDToken token = new MockTUSDToken("tUSD8", "tUSD8");
        PayeeRegistry registry = new PayeeRegistry(3600); // LOCAL TEST timelock (§6)
        PaymentRouter router = new PaymentRouter(address(token), block.chainid, registry);
        // The deployer (broadcast sender) is bootstrapped as the initial attester by the registry
        // constructor; authorizeAttester now requires an authorized caller. Only authorize the demo
        // attester explicitly when the broadcaster is a different account.
        if (!registry.isAttester(DEMO_PAYEE)) {
            registry.authorizeAttester(DEMO_PAYEE);
        }
        registry.registerPayee(
            DEMO_PAYEE_ID,
            DEMO_PAYOUT,
            DEMO_PAYEE, // payee (binding signer)
            uint8(PayeeRegistry.Assurance.L0),
            keccak256("payeelock-agent-demo"),
            keccak256("agent-demo-evidence-ref"),
            0,
            block.timestamp + 7 days
        );
        token.mint(DEMO_PAYEE, 10_000_000);
        token.approve(address(router), 2_500_000);
        vm.stopBroadcast();

        console.logString("AGENT_DEMO_LOCAL_BEGIN");
        console.logString(string.concat("token=", vm.toString(address(token))));
        console.logString(string.concat("registry=", vm.toString(address(registry))));
        console.logString(string.concat("router=", vm.toString(address(router))));
        console.logString(string.concat("payee=", vm.toString(DEMO_PAYEE)));
        console.logString("AGENT_DEMO_LOCAL_END");
    }
}
