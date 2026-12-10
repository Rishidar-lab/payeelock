// SPDX-License-Identifier: MIT
// PayeeIdentityBinderTests — links PayeeLock payees to ERC-8004 identities (PAY-03).
// Added 2026-12-05 by Jennifer (Claude Code). Reuses the shared PayeeLock fixture.

pragma solidity ^0.8.28;

import {PayeeLockTestBase} from "./common/PayeeLockTestBase.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {IdentityRegistry} from "../src/erc8004/IdentityRegistry.sol";
import {PayeeIdentityBinder} from "../src/PayeeIdentityBinder.sol";

contract PayeeIdentityBinderTests is PayeeLockTestBase {
    IdentityRegistry internal identity;
    PayeeIdentityBinder internal binder;

    function setUp() public override {
        super.setUp();
        identity = new IdentityRegistry();
        binder = new PayeeIdentityBinder(identity, registry);
    }

    /// @dev `who` registers an ERC-8004 agent, so agentWallet == who.
    function _registerAgentAs(address who) internal returns (uint256 agentId) {
        vm.prank(who);
        agentId = identity.register("ipfs://payee-card");
    }

    function test_bindAndConfirm_happyPath() public {
        uint256 agentId = _registerAgentAs(payout); // agentWallet == payout (the active binding payout)
        vm.prank(attester);
        binder.bindIdentity(payeeId, agentId);

        assertEq(binder.agentOf(payeeId), agentId);
        assertEq(binder.payeeOf(agentId), payeeId);

        (bool confirmed, uint256 aId, address agentWallet, address po) = binder.confirmPayee(payeeId);
        assertTrue(confirmed);
        assertEq(aId, agentId);
        assertEq(agentWallet, payout);
        assertEq(po, payout);
    }

    function test_bind_walletMismatch_reverts() public {
        uint256 agentId = _registerAgentAs(other); // agentWallet == other != payout
        vm.prank(attester);
        vm.expectRevert(abi.encodeWithSelector(PayeeIdentityBinder.AgentWalletMismatch.selector, other, payout));
        binder.bindIdentity(payeeId, agentId);
    }

    function test_bind_nonAttester_reverts() public {
        uint256 agentId = _registerAgentAs(payout);
        vm.prank(other); // not an authorized attester
        vm.expectRevert(PayeeIdentityBinder.NotAttester.selector);
        binder.bindIdentity(payeeId, agentId);
    }

    function test_bind_unregisteredPayee_reverts() public {
        uint256 agentId = _registerAgentAs(payout);
        vm.prank(attester);
        vm.expectRevert(PayeeIdentityBinder.PayeeNotRegistered.selector);
        binder.bindIdentity(keccak256("not-a-registered-payee"), agentId);
    }

    function test_bind_alreadyBound_reverts() public {
        uint256 agentId = _registerAgentAs(payout);
        vm.prank(attester);
        binder.bindIdentity(payeeId, agentId);
        vm.prank(attester);
        vm.expectRevert(PayeeIdentityBinder.AlreadyBound.selector);
        binder.bindIdentity(payeeId, agentId);
    }

    function test_confirm_unbound_returnsFalse() public view {
        (bool confirmed,,,) = binder.confirmPayee(payeeId); // registered but never bound
        assertFalse(confirmed);
    }

    /// @notice The live check must fail once the payout rotates away from the bound wallet.
    function test_confirm_breaksAfterPayoutRotation() public {
        uint256 agentId = _registerAgentAs(payout);
        vm.prank(attester);
        binder.bindIdentity(payeeId, agentId);

        (bool okBefore,,,) = binder.confirmPayee(payeeId);
        assertTrue(okBefore);

        // Attester rotates the payee's payout to a different address.
        address payout2 = makeAddr("payout2");
        vm.prank(attester);
        registry.scheduleRotation(
            payeeId, payout2, payee, uint8(PayeeRegistry.Assurance.L0), keccak256("n2"), keccak256("e2"), block.timestamp + 7 days
        );
        vm.warp(block.timestamp + TEST_TIMELOCK_SECS + 1);
        registry.activateRotation(payeeId);

        (bool confirmed,, address agentWallet, address po) = binder.confirmPayee(payeeId);
        assertFalse(confirmed); // agent wallet (old payout) no longer equals the active payout
        assertEq(agentWallet, payout);
        assertEq(po, payout2);
    }

    function test_unbind_removesBindingAndConfirmation() public {
        uint256 agentId = _registerAgentAs(payout);
        vm.prank(attester);
        binder.bindIdentity(payeeId, agentId);

        vm.prank(attester);
        binder.unbindIdentity(payeeId);
        assertEq(binder.agentOf(payeeId), 0);

        (bool confirmed,,,) = binder.confirmPayee(payeeId);
        assertFalse(confirmed);
    }

    function test_unbind_notBound_reverts() public {
        vm.prank(attester);
        vm.expectRevert(PayeeIdentityBinder.NotBound.selector);
        binder.unbindIdentity(payeeId);
    }
}
