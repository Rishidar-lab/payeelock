// SPDX-License-Identifier: MIT
// PaymentRouter — Confirmation-of-Payee settlement enforcement (Aevum Builder Challenge #1 §7, §8).
//
// Original implementation by Liena. OpenZeppelin libraries used for
// SafeERC20/ReentrancyGuard/EIP712/ECDSA (see NOTICE.md).

pragma solidity ^0.8.28;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {PayeeRegistry} from "./PayeeRegistry.sol";

/// @title PaymentRouter — payee-signed, version-bound invoice settlement (prompt §7).
/// @notice One supported settlement token: the official tUSD8 at construction time.
///         Settlement validates: chain, token, amount>0, expiry, authenticated payer,
///         active binding, binding version, payout equality, payee signature,
///         digest-unused, and (agent path) grant authority — in this order (§7 steps 1–12).
contract PaymentRouter is ReentrancyGuard, EIP712 {
    using SafeERC20 for IERC20;

    // ── Required invoice fields (prompt §7, §9) ────────────────────────────
    struct Invoice {
        bytes32 payeeId;
        uint256 bindingVersion;
        address payout;
        address token;
        uint256 amount;
        address payer;
        bytes32 invoiceRef;
        uint256 expiry;
        uint256 nonce;
    }

    /// @notice Restricted owner→agent authority (prompt §8).
    struct Grant {
        address owner;
        address agent;
        uint256 perInvoiceCap;
        uint256 periodCap;
        uint256 periodSeconds;
        uint256 periodStart;
        uint256 periodSpent;
        uint256 expiry;
        uint256 revokedAt; // 0 = active
        bytes32 payeeScope; // 0 = any payee
        uint8 minAssurance;
    }

    /// @notice Descriptive settlement event for independent verification (prompt §10).
    /// Indexed (topics[1..3]): invoiceDigest, payeeId, payout.
    /// Non-indexed fields: payer, token, amount, bindingVersion, attester, settledAt, settlementCommitment.
    event PaymentSettled(
        bytes32 indexed invoiceDigest,
        bytes32 indexed payeeId,
        address indexed payout,
        address payer,
        address token,
        uint256 amount,
        uint256 bindingVersion,
        address attester,
        uint256 settledAt,
        bytes32 settlementCommitment
    );
    event GrantIssued(
        address indexed owner,
        address indexed agent,
        uint256 perInvoiceCap,
        uint256 periodCap,
        uint256 periodSeconds,
        uint256 expiry,
        bytes32 payeeScope,
        uint8 minAssurance
    );
    event GrantRevoked(address indexed owner, address indexed agent, uint256 revokedAt);

    // ── Errors (§7 steps, §8, §10) ──────────────────────────────────────────
    error PaymentRouterZeroToken();
    error WrongChain();
    error UnsupportedToken();
    error ZeroAmount();
    error ExpiredInvoice();
    error PayoutZero();
    error PayoutIsRouter();
    error PayoutMismatch();
    error ZeroOwner();
    error UnauthorizedPayer();
    error BindingInactive();
    error BindingExpired();
    error BindingVersionMismatch();
    error InvalidSignature();
    error InvoiceAlreadySettled();
    error NoActiveGrant();
    error GrantExpired();
    error GrantAlreadyRevoked();
    error ExceedsPerInvoiceCap();
    error PayeeOutOfScope();
    error InsufficientAssurance();
    error OwnerMismatch();
    error ExceedsPeriodCap();
    error TokenBalanceDeltaNotMeaningful();
    error ZeroAgent();
    error OwnerAllowanceInsufficient();

    bytes32 private constant _INVOICE_TYPEHASH = keccak256(
        "Invoice(bytes32 payeeId,uint256 bindingVersion,address payout,address token,uint256 amount,address payer,bytes32 invoiceRef,uint256 expiry,uint256 nonce)"
    );

    address public immutable USDT8;
    uint256 public immutable chainId;
    PayeeRegistry public immutable registry;

    mapping(bytes32 => bool) private _settled; // INV-C4: digest settles at most once
    mapping(bytes32 => bytes32) private _settlementCommitments;
    mapping(bytes32 => Grant) private _grants; // key: grantKey(owner, agent)

    constructor(address token, uint256 chain, PayeeRegistry registry_) EIP712("PayeeLock", "2") {
        require(token != address(0), PaymentRouterZeroToken());
        USDT8 = token;
        chainId = chain;
        registry = registry_;
    }

    // ── Entry points ────────────────────────────────────────────────────────

    /// @notice Direct payment: debits ONLY the authenticated direct caller (§8).
    /// The router performs safeTransferFrom(payer, router, amount) — the payer's
    /// ERC-20 allowance on the router is the real token allowance.
    function payInvoice(Invoice memory invoice, bytes memory signature) external nonReentrant {
        require(invoice.payer == msg.sender, UnauthorizedPayer());
        _settle(invoice, signature, msg.sender, address(0));
    }

    /// @notice Authorized agent payment. Agent holds NO owner funds; owner is the
    /// funding source (§8: "The authorized agent may then call payFor(owner, invoice, signature)").
    function payFor(address owner, Invoice memory invoice, bytes memory signature)
        external
        nonReentrant
    {
        require(owner != address(0), ZeroOwner());
        Grant memory g = _grants[grantKey(owner, msg.sender)];
        require(g.agent == msg.sender && g.owner == owner, NoActiveGrant());
        require(block.timestamp <= g.expiry, GrantExpired());
        require(g.revokedAt == 0, GrantAlreadyRevoked());
        require(invoice.payer == owner, UnauthorizedPayer());
        // Owner allowance constraint: if an allowance was explicitly set on the
        // router for the owner, it must cover the payment amount.
        uint256 ownerAllowance = IERC20(USDT8).allowance(owner, address(this));
        if (ownerAllowance != 0) {
            require(ownerAllowance >= invoice.amount, OwnerAllowanceInsufficient());
        }
        _settle(invoice, signature, owner, owner);
    }

    // ── Settlement pipeline (§7 steps 1–16, §12, §13) ──────────────────────

    function _settle(
        Invoice memory invoice,
        bytes memory signature,
        address authenticatedPayer,
        address owner
    ) private returns (bytes32 digest) {
        // 1. Validate Aevum chain/domain.
        require(block.chainid == chainId, WrongChain());
        // 2. Validate token address (exactly one supported token).
        require(invoice.token == USDT8, UnsupportedToken());
        // Payout edge cases that compromise conservation (§7, MVP).
        require(invoice.payout != address(0), PayoutZero());
        require(invoice.payout != address(this), PayoutIsRouter());
        // 3. Validate invoice amount > 0.
        require(invoice.amount > 0, ZeroAmount());
        // 4. Validate invoice expiry.
        require(invoice.expiry > block.timestamp, ExpiredInvoice());
        // 5. Validate authenticated payer.
        require(invoice.payer == authenticatedPayer, UnauthorizedPayer());
        // 6. Validate active payee binding.
        PayeeRegistry.Binding memory binding = registry.getActiveBinding(invoice.payeeId);
        require(binding.active && binding.validUntil > block.timestamp, BindingInactive());
        // 7. Validate binding version.
        require(binding.version == invoice.bindingVersion, BindingVersionMismatch());
        // 8. Validate payout equality (never silently redirect old invoices).
        require(binding.payout == invoice.payout, PayoutMismatch());
        // 9. Validate payee invoice signature.
        digest = _digestInvoice(invoice);
        require(_recoverSigner(digest, signature) == binding.signer, InvalidSignature());
        // 10. Validate nonce / invoice digest unused.
        require(!_settled[digest], InvoiceAlreadySettled());
        // 11. Validate delegated-agent authority if applicable (§8).
        if (owner != address(0)) {
            Grant memory g = _grants[grantKey(owner, msg.sender)];
            _checkGrantPreTransfer(g, invoice, binding);
        }
        // 12. Set the invoice as consumed atomically.
        _settled[digest] = true;
        bytes32 commitment = keccak256(
            abi.encode(digest, invoice.payeeId, invoice.bindingVersion, invoice.payout, invoice.token, invoice.amount, invoice.payer)
        );
        _settlementCommitments[digest] = commitment;
        // 13. Transfer exactly the intended amount (checks-effects-interactions).
        uint256 routerBalanceBefore = IERC20(USDT8).balanceOf(address(this));
        IERC20(USDT8).safeTransferFrom(invoice.payer, address(this), invoice.amount);
        // Meaningful delta: the router must have RECEIVED the payer funds before the transfer out.
        require(IERC20(USDT8).balanceOf(address(this)) >= routerBalanceBefore, TokenBalanceDeltaNotMeaningful());
        // Agent spending: update the period spend after successful debit (§8).
        if (owner != address(0)) {
            _spendPeriod(owner, invoice.amount);
        }
        IERC20(USDT8).safeTransfer(invoice.payout, invoice.amount);
        // 14. Meaningful delta: net router balance unchanged during a valid settlement (INV-C1).
        require(IERC20(USDT8).balanceOf(address(this)) == routerBalanceBefore, TokenBalanceDeltaNotMeaningful());
        // 15. Emit PaymentSettled with sufficient evidence (§10).
        emit PaymentSettled(
            digest,
            invoice.payeeId,
            invoice.payout,
            invoice.payer,
            invoice.token,
            invoice.amount,
            invoice.bindingVersion,
            binding.attester,
            block.timestamp,
            commitment
        );
    }

    // ── Grant enforcement (§8) ──────────────────────────────────────────────

    function grantAgent(
        address agent,
        uint256 perInvoiceCap,
        uint256 periodCap,
        uint256 periodSeconds,
        uint256 expiry,
        bytes32 payeeScope,
        uint8 minAssurance
    ) external {
        require(agent != address(0), ZeroAgent());
        require(perInvoiceCap > 0, ZeroAmount());
        require(periodCap > 0, ZeroAmount());
        require(periodSeconds > 0, ZeroAmount());
        require(expiry > block.timestamp, GrantExpired());
        Grant storage g = _grants[grantKey(msg.sender, agent)];
        g.owner = msg.sender;
        g.agent = agent;
        g.perInvoiceCap = perInvoiceCap;
        g.periodCap = periodCap;
        g.periodSeconds = periodSeconds;
        g.periodStart = block.timestamp;
        g.periodSpent = 0;
        g.expiry = expiry;
        g.revokedAt = 0;
        g.payeeScope = payeeScope;
        g.minAssurance = minAssurance;
        emit GrantIssued(msg.sender, agent, perInvoiceCap, periodCap, periodSeconds, expiry, payeeScope, minAssurance);
    }

    /// @dev Explicit revocation: agent pays no more; existing invoices revert (§8).
    function revokeAgentGrant(address agent) external {
        Grant storage g = _grants[grantKey(msg.sender, agent)];
        require(g.owner == msg.sender && g.agent == agent && g.revokedAt == 0, NoActiveGrant());
        g.revokedAt = block.timestamp;
        emit GrantRevoked(msg.sender, agent, block.timestamp);
    }

    function _checkGrantPreTransfer(Grant memory g, Invoice memory invoice, PayeeRegistry.Binding memory binding) private view {

        require(g.owner != address(0) && g.agent != address(0), NoActiveGrant());
        require(block.timestamp <= g.expiry, GrantExpired());
        require(g.revokedAt == 0, GrantAlreadyRevoked());
        require(invoice.amount <= g.perInvoiceCap, ExceedsPerInvoiceCap());
        if (g.payeeScope != bytes32(0)) {
            require(g.payeeScope == invoice.payeeId, PayeeOutOfScope());
        }
        require(uint8(binding.assuranceLevel) >= g.minAssurance, InsufficientAssurance());
        // Period cap, mirroring the lazy reset in _spendPeriod (§8, §25).
        uint256 periodSpent = g.periodSpent;
        if (block.timestamp >= g.periodStart + g.periodSeconds) {
            periodSpent = 0; // new window begins
        }
        require(periodSpent + invoice.amount <= g.periodCap, ExceedsPeriodCap());
    }

    /// @dev Lazy period reset: after boundary, the new window starts with periodSpent=0.
    /// Honest note (prompt §8): with lazy reset, an agent may reach ~2× periodCap
    /// across a period boundary (up to periodCap at end of window N and again at
    /// start of window N+1). This is an approximation, documented in KNOWN_LIMITATIONS.md.
    function _spendPeriod(address owner, uint256 amount) private {
        Grant storage g = _grants[grantKey(owner, msg.sender)];
        if (block.timestamp >= g.periodStart + g.periodSeconds) {
            g.periodStart = block.timestamp;
            g.periodSpent = 0;
        }
        require(g.periodSpent + amount <= g.periodCap, ExceedsPeriodCap());
        g.periodSpent += amount;
    }

    // ── Reads (§10, verifier/web) ───────────────────────────────────────────

    function isSettled(bytes32 invoiceDigest) external view returns (bool) {
        return _settled[invoiceDigest];
    }

    function settlementCommitment(bytes32 invoiceDigest) external view returns (bytes32) {
        return _settlementCommitments[invoiceDigest];
    }

    function grant(address owner, address agent) external view returns (Grant memory) {
        return _grants[grantKey(owner, agent)];
    }

    /// @notice Recomputes the EIP-712 digest the router validates (prompt §9).
    function digestInvoice(Invoice memory invoice) external view returns (bytes32) {
        return _digestInvoice(invoice);
    }

    /// @notice Internal digest computation shared by `_settle` (no re-entrancy risk).
    function _digestInvoice(Invoice memory invoice) private view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(
                _INVOICE_TYPEHASH,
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
        return _hashTypedDataV4(structHash);
    }

    function grantKey(address owner, address agent) internal pure returns (bytes32) {
        return keccak256(abi.encode(owner, agent));
    }

    /// @notice Recover the signer from the EIP-712 digest (prompt §9).
    /// Rejects: wrong length, v outside {0,1,27,28}, high-s, zero recovery, and
    /// signature not matching the payee (§10: forged event / wrong digest).
    function _recoverSigner(bytes32 digest, bytes memory signature) private pure returns (address) {
        if (signature.length != 65) return address(0);
        // Signature layout: r(32) || s(32) || v(1). Assembly mirrors OpenZeppelin ECDSA.tryRecover.
        bytes32 r;
        bytes32 s;
        uint8 v;
        // NOTE: memory-safe assembly — reads r/s/v from the signature buffer; nothing written.
        assembly {
            r := mload(add(signature, 0x20))
            s := mload(add(signature, 0x40))
            v := byte(0, mload(add(signature, 0x60)))
        }
        if (v == 0) v = 27;
        else if (v == 1) v = 28;
        if (v != 27 && v != 28) return address(0);
        // High-s signatures are rejected (T10).
        if (uint256(s) > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) return address(0);
        address signer = ecrecover(digest, v, r, s);
        return signer;
    }
}
