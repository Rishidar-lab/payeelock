// SPDX-License-Identifier: MIT
// DeployIdentityRegistry -- ERC-8004 Identity Registry + PayeeIdentityBinder on Aevum Testnet.
// REQUIRES human approval before broadcast (prompt §24: signing/broadcasting testnet txs).
// ADDITIVE to the core PayeeLock deployment (DeployAevumTestnet.s.sol): it links the binder
// to an ALREADY-DEPLOYED PayeeRegistry (pass its address via PAYEELOCK_REGISTRY), so the
// verified registry/router deployment is unchanged. For the full procedure see
// docs/TESTNET_SETTLEMENT_VERIFICATION.md.

pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {IdentityRegistry} from "../src/erc8004/IdentityRegistry.sol";
import {PayeeIdentityBinder} from "../src/PayeeIdentityBinder.sol";

contract DeployIdentityRegistry is Script {
    uint256 internal constant AEVUM_CHAIN_ID = 44005; // verified via eth_chainId (0xabe5)

    function run() public {
        require(block.chainid == AEVUM_CHAIN_ID, "must broadcast on Aevum Testnet 44005");
        address registryAddr = vm.envAddress("PAYEELOCK_REGISTRY"); // from the core deployment
        require(registryAddr != address(0), "PAYEELOCK_REGISTRY must be the deployed PayeeRegistry address");
        uint256 deployer = vm.envUint("PAYEELOCK_DEPLOYER_PRIVATE_KEY"); // hex or decimal
        require(deployer != 0, "deployer key must be set (PAYEELOCK_DEPLOYER_PRIVATE_KEY)");

        vm.startBroadcast(deployer);
        IdentityRegistry identity = new IdentityRegistry();
        PayeeIdentityBinder binder = new PayeeIdentityBinder(identity, PayeeRegistry(registryAddr));
        vm.stopBroadcast();

        console.log("=== PayeeLock ERC-8004 deployment (manual approval required) ===");
        console.log("AEVUM_CHAIN_ID:", AEVUM_CHAIN_ID);
        console.log("PAYEELOCK_REGISTRY (existing):", registryAddr);
        console.log("ERC8004_IDENTITY_REGISTRY:", address(identity));
        console.log("PAYEE_IDENTITY_BINDER:", address(binder));
        require(address(binder.identity()) == address(identity), "binder identity wiring");
        require(address(binder.payeeRegistry()) == registryAddr, "binder registry wiring");

        string memory manifest = string.concat(
            "{\"chainId\":",
            vm.toString(uint256(AEVUM_CHAIN_ID)),
            ",\"payeeRegistry\":\"",
            addrToStr(registryAddr),
            "\",\"identityRegistry\":\"",
            addrToStr(address(identity)),
            "\",\"payeeIdentityBinder\":\"",
            addrToStr(address(binder)),
            "\",\"erc8004\":\"draft-2025-08-13\",\"generatedAtUtc\":",
            vm.toString(block.timestamp),
            "}"
        );
        try vm.writeFile("deployments/aevum-erc8004-manifest.json", manifest) {
            console.logString("manifest written to deployments/aevum-erc8004-manifest.json");
        } catch {
            console.logString("NOTE: writeFile blocked -- print manifest for manual persistence:");
        }
        console.logString("ERC8004_MANIFEST_JSON_BEGIN");
        console.logString(manifest);
        console.logString("ERC8004_MANIFEST_JSON_END");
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
