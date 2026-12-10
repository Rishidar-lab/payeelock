// SPDX-License-Identifier: MIT
// DeployAevumTestnet -- PayeeRegistry + PaymentRouter deployment to Aevum Testnet (prompt §16).
// REQUIRES human approval before broadcast (prompt §24: signing/broadcasting).
// For LOCAL mock-chain testing see SmokeLocal.s.sol (MockTUSDToken + local anvil).

pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {PaymentRouter} from "../src/PaymentRouter.sol";
import {Vm} from "forge-std/Vm.sol";

contract DeployAevumTestnet is Script {
    // Official tUSD8 on Aevum Testnet (verified on-chain via RPC + wiki.qday.info/Knowledge/reference/tokens).
    address internal constant USDT8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    uint256 internal constant AEVUM_CHAIN_ID = 44005; // verified via eth_chainId on the RPC (0xabe5)

    function run() public {
        require(block.chainid == AEVUM_CHAIN_ID, "must broadcast on Aevum Testnet 44005");
        uint256 deployer = vm.envUint("PAYEELOCK_DEPLOYER_PRIVATE_KEY"); // hex or decimal
        require(deployer != 0, "deployer key must be set (PAYEELOCK_DEPLOYER_PRIVATE_KEY)");
        vm.startBroadcast(deployer);
        // Production timelock: 24 hours (prompt §6).
        // SECURITY: the broadcasting deployer becomes the registry's initial attester (constructor
        // bootstrap). A separate designated attester can only be added by the deployer, AFTER this
        // script: `registry.authorizeAttester(<attester>)` signed by the deployer key. If the
        // deployer is itself the attester (single-wallet demo), no authorizeAttester call is needed
        // (it would revert with AttesterAlreadyAuthorized).
        PayeeRegistry registry = new PayeeRegistry(86400);
        PaymentRouter router = new PaymentRouter(USDT8, AEVUM_CHAIN_ID, registry);
        vm.stopBroadcast();

        address registryAddr = address(registry);
        address routerAddr = address(router);
        console.log("=== PayeeLock Aevum Testnet Deployment (manual approval required) ===");
        console.log("AEVUM_CHAIN_ID:", AEVUM_CHAIN_ID);
        console.log("PAYEELOCK_REGISTRY:", registryAddr);
        console.log("PAYEELOCK_ROUTER:", routerAddr);
        console.log("USDT8:", USDT8);
        console.logString("TIMELOCK_SECS (production):");
        console.logString(vm.toString(uint256(86400)));
        console.log("INITIAL_ATTESTER (deployer):", vm.addr(deployer));
        require(registry.isAttester(vm.addr(deployer)), "deployer must be the bootstrapped initial attester");
        require(registry.attesterCount() == 1, "exactly one attester expected after deployment");

        // Write deployment manifest (§16):
        string memory manifest = string.concat(
            "{\"chainId\":",
            vm.toString(uint256(AEVUM_CHAIN_ID)),
            ",\"rpc\":\"https://rpc-test.qday.info\",\"explorer\":\"https://explorer-test.qday.info\",\"usdt8\":\"",
            addrToStr(USDT8),
            "\",\"usdt8Decimals\":6,\"registry\":\"",
            addrToStr(registryAddr),
            "\",\"router\":\"",
            addrToStr(routerAddr),
            "\",\"registryTimelockSecs\":86400,\"generatedAtUtc\":",
            vm.toString(block.timestamp),
            "}"
        );
        // Foundry writeFile is restricted in some setups; always print the manifest for manual persistence.
        try vm.writeFile("deployments/aevum-testnet-manifest.json", manifest) {
            console.logString("manifest written to deployments/aevum-testnet-manifest.json");
        } catch {
            console.logString("NOTE: writeFile blocked -- print manifest for manual persistence:");
        }
        console.logString("MANIFEST_JSON_BEGIN");
        console.logString(manifest);
        console.logString("MANIFEST_JSON_END");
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
