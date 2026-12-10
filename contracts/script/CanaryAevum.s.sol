// SPDX-License-Identifier: MIT
// CanaryAevum — read-only on-chain feasibility canary (prompt §15, §16).
// Deployed on Aevum Testnet as a disposable probe. REQUIRES approval to broadcast.

pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {PayeeLockCanary} from "../src/Canary.sol";
import {PaymentRouter} from "../src/PaymentRouter.sol";

contract CanaryAevum is Script {
    function run() public {
        require(block.chainid == 44005, "canary must run on Aevum Testnet");
        address router = vm.envAddress("PAYEELOCK_CANARY_ROUTER");
        address registry = vm.envAddress("PAYEELOCK_CANARY_REGISTRY");

        PayeeLockCanary canary = new PayeeLockCanary(router, registry, 0x456569838f1d43009A91ebA4263147Afd7233483);
        console.logString("=== PayeeLock Aevum Canary ===");
        console.logString(vm.toString(address(canary)));

        // 1) Verify bytecode deploys + reads work on-chain (§15: EVM rules test).
        (string memory symbol, uint8 decimals, uint256 totalSupply) = canary.tokenInfo();
        require(canary.chainId() == 44005, "canary chainId mismatch");
        require(canary.routerChainId() == 44005, "router chainId mismatch");
        require(keccak256(abi.encodePacked(symbol)) == keccak256(abi.encodePacked("tUSD8")), "token symbol mismatch");
        require(decimals == 6, "token decimals != 6");
        console.logString("tUSD8 symbol:");
        console.logString(symbol);
        console.logString("tUSD8 decimals:");
        console.logString(vm.toString(uint256(decimals)));
        console.logString("tUSD8 totalSupply:");
        console.logString(vm.toString(totalSupply));

        // 2) Router digest (EIP-712) computes (§9).
        PaymentRouter.Invoice memory probe = PaymentRouter.Invoice({
            payeeId: keccak256("canary-probe"),
            bindingVersion: 1,
            payout: address(0xBEEF),
            token: 0x456569838f1d43009A91ebA4263147Afd7233483,
            amount: 0,
            payer: address(0xBEEF),
            invoiceRef: keccak256("canary"),
            expiry: block.timestamp,
            nonce: 0
        });
        bytes32 digest = canary.routerDigest(probe);
        require(digest != 0, "canary: zero digest");
        console.logString("router digest (probe):");
        console.logString(vm.toString(digest));

        // 3) Settlement state readable.
        require(canary.isSettled(digest) == false, "canary: unexpected settled state");
        (bool authorized, uint256 authorizedAt, uint256 revokedAt) = canary.attesterRecord(router);
        console.logString("router attester authorized:");
        console.logString(authorized ? "true" : "false");
        console.logString("canary OK");
    }
}
