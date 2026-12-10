// SPDX-License-Identifier: MIT
// PayeeIdentityBinder — links a PayeeLock payee to its ERC-8004 agent identity.
//
// Added 2026-12-05 by Jennifer (Claude Code) for PAY-03 (ERC-8004 integration).
//
// This is an ADDITIVE confirmation layer. It does NOT modify the verified
// PayeeRegistry / PaymentRouter (settlement behaviour and the 61/61 contract test
// gate are unchanged). It binds a PayeeLock `payeeId` to an ERC-8004 `agentId`
// and offers `confirmPayee()`.
//
// WHAT confirmPayee ACTUALLY PROVES (and what it does NOT): confirmed==true means
// (1) a TRUSTED PayeeRegistry attester bound this payeeId<->agentId, AND (2) the
// ERC-8004 agent's CURRENT wallet equals the payee's active payout. The ERC-8004
// identity is self-asserted / permissionless (the Reputation + Validation
// registries are out of scope), and this layer does NOT read the registry's
// nameCommitment or verify any real-world identity. So the boolean reduces to
// "an attester vouched for this payout, and a self-registered identity's wallet
// matches it" — NOT a vetted legal identity, NOT a name match, and NOT proof that
// the identity's NFT owner equals the payout. Relying parties must not read more
// into it than that (see docs/ERC8004_INTEGRATION.md).
//
// Settlement-time enforcement (making PaymentRouter require confirmPayee) is a
// deliberate non-goal here: it would change the already-verified router. See
// docs/ERC8004_INTEGRATION.md for that trade-off and the owner decision.

pragma solidity ^0.8.28;

import {PayeeRegistry} from "./PayeeRegistry.sol";
import {IdentityRegistry} from "./erc8004/IdentityRegistry.sol";

contract PayeeIdentityBinder {
    IdentityRegistry public immutable identity;
    PayeeRegistry public immutable payeeRegistry;

    mapping(bytes32 => uint256) private _agentOf; // payeeId => agentId (0 = unbound)
    mapping(uint256 => bytes32) private _payeeOf; // agentId => payeeId (0 = unbound)

    event PayeeIdentityBound(bytes32 indexed payeeId, uint256 indexed agentId, address indexed agentWallet);
    event PayeeIdentityUnbound(bytes32 indexed payeeId, uint256 indexed agentId);

    error NotAttester();
    error PayeeNotRegistered();
    error AlreadyBound();
    error AgentAlreadyBound();
    error NotBound();
    error AgentWalletMismatch(address agentWallet, address payout);

    constructor(IdentityRegistry identity_, PayeeRegistry payeeRegistry_) {
        identity = identity_;
        payeeRegistry = payeeRegistry_;
    }

    /// @dev Only an attester authorized by the SAME PayeeRegistry may bind/unbind,
    /// reusing the registry's authorization set rather than inventing a new one.
    modifier onlyAttester() {
        if (!payeeRegistry.isAttester(msg.sender)) revert NotAttester();
        _;
    }

    /// @notice Bind `payeeId` to ERC-8004 `agentId`. Requires the payee to be
    /// registered and the agent's current wallet to equal the active payout at bind
    /// time. NOTE: the agent is a self-asserted ERC-8004 identity and this is an
    /// attester trust decision — it does NOT establish a vetted real-world identity
    /// (see the contract header). confirmPayee re-checks the wallet==payout equality live.
    function bindIdentity(bytes32 payeeId, uint256 agentId) external onlyAttester {
        if (!payeeRegistry.isRegistered(payeeId)) revert PayeeNotRegistered();
        if (_agentOf[payeeId] != 0) revert AlreadyBound();
        if (_payeeOf[agentId] != bytes32(0)) revert AgentAlreadyBound();

        address agentWallet = identity.getAgentWallet(agentId);
        PayeeRegistry.Binding memory b = payeeRegistry.getActiveBinding(payeeId);
        if (agentWallet == address(0) || agentWallet != b.payout) {
            revert AgentWalletMismatch(agentWallet, b.payout);
        }

        _agentOf[payeeId] = agentId;
        _payeeOf[agentId] = payeeId;
        emit PayeeIdentityBound(payeeId, agentId, agentWallet);
    }

    /// @notice Remove a binding (e.g. before rebinding after an identity change).
    function unbindIdentity(bytes32 payeeId) external onlyAttester {
        uint256 agentId = _agentOf[payeeId];
        if (agentId == 0) revert NotBound();
        delete _agentOf[payeeId];
        delete _payeeOf[agentId];
        emit PayeeIdentityUnbound(payeeId, agentId);
    }

    function agentOf(bytes32 payeeId) external view returns (uint256) {
        return _agentOf[payeeId];
    }

    function payeeOf(uint256 agentId) external view returns (bytes32) {
        return _payeeOf[agentId];
    }

    /// @notice Confirmation of Payee via ERC-8004 identity — a LIVE recheck, NOT a
    /// name/identity verification (see the contract header for exactly what
    /// confirmed==true does and does not prove). True iff the payee is registered
    /// with an active, unexpired binding AND a trusted attester bound it to an agent
    /// whose CURRENT wallet still equals that active payout. If the payout rotates
    /// away from the agent wallet, confirmation fails — as it must.
    function confirmPayee(bytes32 payeeId)
        external
        view
        returns (bool confirmed, uint256 agentId, address agentWallet, address payout)
    {
        agentId = _agentOf[payeeId];
        if (agentId == 0 || !payeeRegistry.isRegistered(payeeId)) {
            return (false, agentId, address(0), address(0));
        }
        agentWallet = identity.getAgentWallet(agentId);
        PayeeRegistry.Binding memory b = payeeRegistry.getActiveBinding(payeeId);
        payout = b.payout;
        confirmed =
            agentWallet != address(0) &&
            agentWallet == payout &&
            b.active &&
            b.validUntil > block.timestamp;
    }
}
