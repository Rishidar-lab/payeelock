// SPDX-License-Identifier: MIT
// IdentityRegistryTests — ERC-8004 Identity Registry behaviour (PAY-03 integration).
// Added 2026-12-05 by Jennifer (Claude Code).

pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {IdentityRegistry} from "../../src/erc8004/IdentityRegistry.sol";

contract IdentityRegistryTests is Test {
    IdentityRegistry internal reg;

    address internal alice;
    address internal bob;
    address internal wallet;
    uint256 internal walletKey;
    address internal otherWallet;
    uint256 internal otherKey;

    bytes32 private constant SET_AGENT_WALLET_TYPEHASH =
        keccak256("SetAgentWallet(uint256 agentId,address owner,address newWallet,uint256 nonce,uint256 deadline)");

    function setUp() public {
        reg = new IdentityRegistry();
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        (wallet, walletKey) = makeAddrAndKey("wallet");
        (otherWallet, otherKey) = makeAddrAndKey("otherWallet");
    }

    // ── Registration + incremental ids + seeded wallet ──────────────────────
    function test_register_mintsIncrementalIds_andSeedsWalletToOwner() public {
        vm.prank(alice);
        uint256 a1 = reg.register();
        assertEq(a1, 1);
        assertEq(reg.ownerOf(a1), alice);
        assertEq(reg.getAgentWallet(a1), alice); // reserved key seeded to the registrant
        assertEq(reg.totalAgents(), 1);

        vm.prank(bob);
        uint256 a2 = reg.register("ipfs://bar");
        assertEq(a2, 2);
        assertEq(reg.ownerOf(a2), bob);
        assertEq(reg.getAgentWallet(a2), bob);
        assertEq(reg.agentURI(a2), "ipfs://bar");
    }

    function test_register_emitsRegistered() public {
        vm.expectEmit(true, true, false, true, address(reg));
        emit IdentityRegistry.Registered(1, "ipfs://card", alice);
        vm.prank(alice);
        reg.register("ipfs://card");
    }

    // ── Metadata ────────────────────────────────────────────────────────────
    function test_register_withMetadata_storesAndReadsBack() public {
        IdentityRegistry.MetadataEntry[] memory m = new IdentityRegistry.MetadataEntry[](1);
        m[0] = IdentityRegistry.MetadataEntry({metadataKey: "a2a", metadataValue: bytes("https://agent.example/a2a")});
        vm.prank(alice);
        uint256 a = reg.register("https://agent.example/card.json", m);
        assertEq(reg.getMetadata(a, "a2a"), bytes("https://agent.example/a2a"));
        assertEq(reg.agentURI(a), "https://agent.example/card.json");
    }

    function test_register_withReservedKeyInMetadata_reverts() public {
        IdentityRegistry.MetadataEntry[] memory m = new IdentityRegistry.MetadataEntry[](1);
        m[0] = IdentityRegistry.MetadataEntry({metadataKey: "agentWallet", metadataValue: abi.encode(address(0xBEEF))});
        vm.prank(alice);
        vm.expectRevert(IdentityRegistry.ReservedMetadataKey.selector);
        reg.register("uri", m);
    }

    function test_setMetadata_reservedKey_reverts() public {
        vm.prank(alice);
        uint256 a = reg.register();
        vm.prank(alice);
        vm.expectRevert(IdentityRegistry.ReservedMetadataKey.selector);
        reg.setMetadata(a, "agentWallet", abi.encode(address(0xBEEF)));
    }

    function test_setMetadata_roundTrip_ownerOnly() public {
        vm.prank(alice);
        uint256 a = reg.register();
        vm.prank(bob);
        vm.expectRevert(IdentityRegistry.NotAuthorized.selector);
        reg.setMetadata(a, "k", bytes("v"));
        vm.prank(alice);
        reg.setMetadata(a, "k", bytes("v"));
        assertEq(reg.getMetadata(a, "k"), bytes("v"));
    }

    // ── agentURI ───────────────────────────────────────────────────────────
    function test_setAgentURI_ownerOnly() public {
        vm.prank(alice);
        uint256 a = reg.register();
        vm.prank(bob);
        vm.expectRevert(IdentityRegistry.NotAuthorized.selector);
        reg.setAgentURI(a, "x");
        vm.prank(alice);
        reg.setAgentURI(a, "ipfs://new");
        assertEq(reg.agentURI(a), "ipfs://new");
    }

    // ── setAgentWallet (EIP-712 by the new wallet; owner- and nonce-bound) ───
    function test_setAgentWallet_validSignature_updatesWallet() public {
        vm.prank(alice);
        uint256 a = reg.register();
        uint256 deadline = block.timestamp + 1 days;
        bytes memory sig = _signSetWallet(walletKey, a, alice, wallet, reg.walletNonce(a), deadline);
        vm.prank(alice);
        reg.setAgentWallet(a, wallet, deadline, sig);
        assertEq(reg.getAgentWallet(a), wallet);
    }

    function test_setAgentWallet_wrongSigner_reverts() public {
        vm.prank(alice);
        uint256 a = reg.register();
        uint256 deadline = block.timestamp + 1 days;
        // Signed by otherKey, but the claimed new wallet is `wallet` → not valid for `wallet`.
        bytes memory sig = _signSetWallet(otherKey, a, alice, wallet, reg.walletNonce(a), deadline);
        vm.prank(alice);
        vm.expectRevert(IdentityRegistry.InvalidWalletSignature.selector);
        reg.setAgentWallet(a, wallet, deadline, sig);
    }

    function test_setAgentWallet_expired_reverts() public {
        vm.prank(alice);
        uint256 a = reg.register();
        uint256 deadline = block.timestamp + 100;
        bytes memory sig = _signSetWallet(walletKey, a, alice, wallet, reg.walletNonce(a), deadline);
        vm.warp(deadline + 1); // now strictly past the deadline
        vm.prank(alice);
        vm.expectRevert(IdentityRegistry.SignatureExpired.selector);
        reg.setAgentWallet(a, wallet, deadline, sig);
    }

    function test_setAgentWallet_nonOwner_reverts() public {
        vm.prank(alice);
        uint256 a = reg.register();
        uint256 deadline = block.timestamp + 1 days;
        bytes memory sig = _signSetWallet(walletKey, a, alice, wallet, reg.walletNonce(a), deadline);
        vm.prank(bob);
        vm.expectRevert(IdentityRegistry.NotAuthorized.selector);
        reg.setAgentWallet(a, wallet, deadline, sig);
    }

    function test_setAgentWallet_zeroWallet_reverts() public {
        vm.prank(alice);
        uint256 a = reg.register();
        vm.prank(alice);
        vm.expectRevert(IdentityRegistry.ZeroWallet.selector);
        reg.setAgentWallet(a, address(0), block.timestamp + 1, "");
    }

    function test_unsetAgentWallet() public {
        vm.prank(alice);
        uint256 a = reg.register();
        vm.prank(alice);
        reg.unsetAgentWallet(a);
        assertEq(reg.getAgentWallet(a), address(0));
    }

    // ── Transfer clears the reserved wallet ─────────────────────────────────
    function test_transfer_clearsAgentWallet() public {
        vm.prank(alice);
        uint256 a = reg.register();
        assertEq(reg.getAgentWallet(a), alice);
        vm.prank(alice);
        reg.transferFrom(alice, bob, a);
        assertEq(reg.ownerOf(a), bob);
        assertEq(reg.getAgentWallet(a), address(0)); // cleared on transfer per spec
    }

    // Regression for the _safeMint->_mint CEI fix: a contract with NO
    // onERC721Received can register (which would revert under _safeMint), and its
    // agentWallet seeds correctly (no receiver-callback reentrancy window).
    function test_register_fromNonReceiverContract_succeeds() public {
        PlainHolder holder = new PlainHolder();
        uint256 a = holder.doRegister(reg);
        assertEq(reg.ownerOf(a), address(holder));
        assertEq(reg.getAgentWallet(a), address(holder));
    }

    // ── Replay hardening (independent-review finding: cross-transfer / unset) ─
    // The setAgentWallet authorization is bound to the agent's CURRENT owner and a
    // per-agent nonce, and is single-use. These lock that in.

    function test_setAgentWallet_replayAcrossTransfers_reverts() public {
        vm.prank(alice);
        uint256 a = reg.register();
        uint256 deadline = block.timestamp + 365 days;
        // Sign at the current (owner=alice, nonce=0) but DO NOT use it, so a later
        // rejection is caused by the transfer bump / owner rebinding, not a prior set.
        bytes memory sig = _signSetWallet(walletKey, a, alice, wallet, reg.walletNonce(a), deadline);

        // A new owner cannot replay alice's authorization.
        vm.prank(alice);
        reg.transferFrom(alice, bob, a);
        assertEq(reg.getAgentWallet(a), address(0)); // cleared on transfer
        vm.prank(bob);
        vm.expectRevert(IdentityRegistry.InvalidWalletSignature.selector);
        reg.setAgentWallet(a, wallet, deadline, sig);

        // Round-trip back to alice: the owner now MATCHES the signature again, but the
        // two transfers advanced the nonce — so the still-unused signature is dead purely
        // because of the transfer bump (this isolates it from the owner rebinding above).
        vm.prank(bob);
        reg.transferFrom(bob, alice, a);
        assertEq(reg.ownerOf(a), alice);
        vm.prank(alice);
        vm.expectRevert(IdentityRegistry.InvalidWalletSignature.selector);
        reg.setAgentWallet(a, wallet, deadline, sig);
    }

    function test_setAgentWallet_replayAfterUnset_reverts() public {
        vm.prank(alice);
        uint256 a = reg.register();
        uint256 deadline = block.timestamp + 365 days;
        // Unused signature at the seeded nonce; the owner never changes, so only the
        // unset's nonce bump can invalidate it.
        bytes memory sig = _signSetWallet(walletKey, a, alice, wallet, reg.walletNonce(a), deadline);

        vm.prank(alice);
        reg.unsetAgentWallet(a); // bumps the nonce even though the wallet was only seeded
        assertEq(reg.getAgentWallet(a), address(0));

        vm.prank(alice);
        vm.expectRevert(IdentityRegistry.InvalidWalletSignature.selector);
        reg.setAgentWallet(a, wallet, deadline, sig);
    }

    function test_setAgentWallet_nonceIsSingleUse() public {
        vm.prank(alice);
        uint256 a = reg.register();
        uint256 deadline = block.timestamp + 365 days;
        assertEq(reg.walletNonce(a), 0);
        bytes memory sig0 = _signSetWallet(walletKey, a, alice, wallet, 0, deadline);
        vm.prank(alice);
        reg.setAgentWallet(a, wallet, deadline, sig0);
        assertEq(reg.walletNonce(a), 1);

        // Replaying the same (nonce-0) signature is rejected...
        vm.prank(alice);
        vm.expectRevert(IdentityRegistry.InvalidWalletSignature.selector);
        reg.setAgentWallet(a, wallet, deadline, sig0);

        // ...but a fresh signature over nonce 1 works (re-set to a different wallet).
        bytes memory sig1 = _signSetWallet(otherKey, a, alice, otherWallet, 1, deadline);
        vm.prank(alice);
        reg.setAgentWallet(a, otherWallet, deadline, sig1);
        assertEq(reg.getAgentWallet(a), otherWallet);
        assertEq(reg.walletNonce(a), 2);
    }

    function test_selfTransfer_clearsAgentWallet_andBumpsNonce() public {
        vm.prank(alice);
        uint256 a = reg.register();
        uint256 n0 = reg.walletNonce(a);
        assertEq(reg.getAgentWallet(a), alice);
        vm.prank(alice);
        reg.transferFrom(alice, alice, a); // self-transfer still clears + bumps
        assertEq(reg.ownerOf(a), alice);
        assertEq(reg.getAgentWallet(a), address(0));
        assertGt(reg.walletNonce(a), n0);
    }

    function _signSetWallet(
        uint256 key,
        uint256 agentId,
        address owner_,
        address newWallet,
        uint256 nonce,
        uint256 deadline
    ) internal view returns (bytes memory) {
        bytes32 structHash =
            keccak256(abi.encode(SET_AGENT_WALLET_TYPEHASH, agentId, owner_, newWallet, nonce, deadline));
        bytes32 domain = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes("ERC-8004 Identity Registry")),
                keccak256(bytes("1")),
                block.chainid,
                address(reg)
            )
        );
        bytes32 digest = keccak256(abi.encodePacked(hex"1901", domain, structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(r, s, v);
    }
}

/// @dev A contract with NO onERC721Received — proves register() uses _mint
/// (registration from a plain contract succeeds; _safeMint would revert).
contract PlainHolder {
    function doRegister(IdentityRegistry reg) external returns (uint256) {
        return reg.register("ipfs://plain");
    }
}
