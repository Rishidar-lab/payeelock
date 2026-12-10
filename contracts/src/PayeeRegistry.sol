// SPDX-License-Identifier: MIT
// PayeeRegistry — Append-only payee identity bindings (Aevum Builder Challenge #1 §5, §6).
//
// Original implementation by Liena. OpenZeppelin libraries used for
// ReentrancyGuard/EIP712/ECDSA/SafeERC20 (see NOTICE.md).

pragma solidity ^0.8.28;

contract PayeeRegistry {
    /// @notice Assurance levels for payee bindings (prompt §5).
    /// L1 "Domain control, only if actually verified" is enumerated, but L1 is NOT
    /// implemented as a legally verified business identity, and L2/L3 (regulated KYB)
    /// are outside this MVP (prompt §5: "Do not call L0 or simulated L1 a legally
    /// verified business identity").
    enum Assurance {
        L0, // Self-asserted / key-control demonstration
        L1, // Domain control — must be actually verified
        L2, // Registry-checked, outside the MVP
        L3 // Regulated KYB, outside the MVP
    }

    struct Binding {
        bytes32 payeeId;
        uint256 version;
        address payout;
        address signer; // invoice signer (EIP-712)
        address attester;
        bytes32 nameCommitment;
        uint8 assuranceLevel;
        bytes32 evidenceRef;
        uint256 validFrom;
        uint256 validUntil;
        uint256 scheduledAt;
        uint256 supersededAt; // 0 = not superseded
        bool active;
        bool rotationCancelled;
    }

    struct PayeeEntry {
        bool registered;
        uint256 activeVersion;
        uint256 nextVersion; // highest issued version (active or scheduled)
        uint256 pendingVersion; // scheduled rotation (0 = none)
        Binding activeBinding;
    }

    struct AttesterRecord {
        bool authorized;
        uint256 authorizedAt;
        uint256 revokedAt; // 0 = not revoked
    }

    // --- Events ---
    event PayeeRegistered(
        bytes32 indexed payeeId,
        uint256 indexed version,
        address indexed payout,
        address signer,
        address attester,
        uint8 assuranceLevel,
        uint256 validFrom,
        uint256 validUntil
    );
    event PayeeBindingScheduled(
        bytes32 indexed payeeId,
        uint256 indexed version,
        address payout,
        address signer,
        uint8 assuranceLevel,
        uint256 scheduledAt,
        uint256 validUntil
    );
    event PayeeBindingActivated(
        bytes32 indexed payeeId,
        uint256 indexed version,
        address payout,
        address signer,
        uint8 assuranceLevel,
        uint256 activatedAt
    );
    event PayeeBindingCancelled(bytes32 indexed payeeId, uint256 indexed version, uint256 cancelledAt);
    event AttesterAuthorized(address indexed attester);
    event AttesterRevoked(address indexed attester, uint256 revokedAt);

    // --- Errors ---
    error PayeeNotRegistered();
    error PayeeAlreadyRegistered();
    error PayeeIdZero();
    error InvalidPayout();
    error InvalidSigner();
    error AssuranceLevelInvalid();
    error InvalidValidityWindow();
    error AttesterUnauthorized();
    error AttesterNotAuthorized();
    error AttesterZero();
    error AttesterAlreadyAuthorized();
    error LastAttester();
    error NoScheduledRotation();
    error RotationAlreadyCancelled();
    error RotationActive();
    error TimelockNotElapsed();

    /// @notice Production reference timelock: 24 hours (prompt §6).
    /// Test deployments must pass a clearly-labeled test-specific value via constructor.
    uint256 public immutable TIMELOCK_SECS;

    mapping(bytes32 => PayeeEntry) private _entries;
    mapping(bytes32 => mapping(uint256 => Binding)) private _versions;
    mapping(address => AttesterRecord) private _attesters;
    /// @notice Number of currently authorized attesters (never drops to zero after deployment).
    uint256 public attesterCount;

    /// @dev SECURITY: the deployer (msg.sender) is bootstrapped as the initial attester. This is the
    /// ONLY path that creates an attester without an already-authorized caller. Deploy from an EOA
    /// (or a contract able to call `authorizeAttester`): a deployment through a generic factory makes
    /// the factory the sole attester and leaves the registry unmanageable.
    constructor(uint256 timelockSecs) {
        require(timelockSecs > 0, "PayeeRegistry: zero timelock");
        TIMELOCK_SECS = timelockSecs;
        _attesters[msg.sender].authorized = true;
        _attesters[msg.sender].authorizedAt = block.timestamp;
        attesterCount = 1;
        emit AttesterAuthorized(msg.sender);
    }

    modifier requireAttester() {
        require(_attesters[msg.sender].authorized, AttesterUnauthorized());
        _;
    }

    // ── Attester management ─────────────────────────────────────────────────

    /// @notice Explicit attester authorization (prompt §5, §6). Auditable via AttesterAuthorized event.
    /// @dev SECURITY: requires the CALLER to be an already-authorized attester. Without this check any
    /// account could authorize itself, schedule a rotation of any payee and revoke the legitimate
    /// attester (reproduced on local Anvil 2026-11-30). The initial attester is the deployer.
    function authorizeAttester(address attester) external requireAttester() {
        require(attester != address(0), AttesterZero());
        require(!_attesters[attester].authorized, AttesterAlreadyAuthorized());
        _attesters[attester].authorized = true;
        _attesters[attester].authorizedAt = block.timestamp;
        attesterCount += 1;
        emit AttesterAuthorized(attester);
    }

    /// @notice Permission change is auditable via AttesterRevoked event.
    /// Requires the CALLER to be authorized and the target to be authorized.
    /// @dev SECURITY: the last authorized attester cannot be revoked. Since authorization now needs an
    /// authorized caller, an empty attester set could never be refilled (registry unmanageable).
    function revokeAttester(address attester) external requireAttester() {
        require(_attesters[attester].authorized, AttesterNotAuthorized());
        require(attesterCount > 1, LastAttester());
        attesterCount -= 1;
        _attesters[attester].authorized = false;
        _attesters[attester].revokedAt = block.timestamp;
        emit AttesterRevoked(attester, block.timestamp);
    }

    function isAttester(address attester) external view returns (bool) {
        return _attesters[attester].authorized;
    }

    function attesterRecord(address attester)
        external
        view
        returns (bool authorized, uint256 authorizedAt, uint256 revokedAt)
    {
        AttesterRecord storage r = _attesters[attester];
        return (r.authorized, r.authorizedAt, r.revokedAt);
    }

    // ── Payee registration (initial binding) ───────────────────────────────

    /// @dev Attester (msg.sender) appends an initial active binding for payeeId.
    /// No timelock on first registration; rotation flows (§6) apply when rotating details.
    function registerPayee(
        bytes32 payeeId,
        address payout,
        address signer,
        uint8 assuranceLevel,
        bytes32 nameCommitment,
        bytes32 evidenceRef,
        uint256 validFrom,
        uint256 validUntil
    ) external requireAttester() returns (uint256 version) {
        PayeeEntry storage entry = _entries[payeeId];
        require(payeeId != bytes32(0), PayeeIdZero());
        require(!entry.registered, PayeeAlreadyRegistered());
        _validateBindingParams(payout, signer, assuranceLevel, validFrom, validUntil);

        version = entry.activeVersion + 1;
        Binding storage b = _versions[payeeId][version];
        b.payeeId = payeeId;
        b.version = version;
        b.payout = payout;
        b.signer = signer;
        b.attester = msg.sender;
        b.nameCommitment = nameCommitment;
        b.assuranceLevel = assuranceLevel;
        b.evidenceRef = evidenceRef;
        b.validFrom = validFrom == 0 ? block.timestamp : validFrom;
        b.validUntil = validUntil;
        b.scheduledAt = 0;
        b.supersededAt = 0;
        b.active = true;
        b.rotationCancelled = false;

        entry.registered = true;
        entry.activeVersion = version;
        entry.nextVersion = version;
        entry.pendingVersion = 0;
        entry.activeBinding = b; // copy into entry

        emit PayeeRegistered(
            payeeId,
            version,
            payout,
            signer,
            msg.sender,
            assuranceLevel,
            b.validFrom,
            validUntil
        );
    }

    // ── Rotation + timelock (prompt §6) ────────────────────────────────────

    /// @dev Schedule a new binding. Old binding stays active until activateRotation.
    /// Requires attester authorization (any currently authorized attester).
    function scheduleRotation(
        bytes32 payeeId,
        address payout,
        address signer,
        uint8 assuranceLevel,
        bytes32 nameCommitment,
        bytes32 evidenceRef,
        uint256 validUntil
    ) external requireAttester() returns (uint256 version) {
        PayeeEntry storage entry = _entries[payeeId];
        require(entry.registered, PayeeNotRegistered());
        Binding storage active = entry.activeBinding;
        require(active.active && active.validUntil > block.timestamp, "PayeeRegistry: binding inactive or expired");
        _validateBindingParams(payout, signer, assuranceLevel, 0, validUntil);

        version = entry.activeVersion + 1;
        Binding storage b = _versions[payeeId][version];
        b.payeeId = payeeId;
        b.version = version;
        b.payout = payout;
        b.signer = signer;
        b.attester = msg.sender;
        b.nameCommitment = nameCommitment;
        b.assuranceLevel = assuranceLevel;
        b.evidenceRef = evidenceRef;
        b.validFrom = block.timestamp;
        b.validUntil = validUntil;
        b.scheduledAt = block.timestamp;
        b.supersededAt = 0;
        b.active = false;
        b.rotationCancelled = false;

        entry.nextVersion = version;
        entry.pendingVersion = version;
        emit PayeeBindingScheduled(payeeId, version, payout, signer, assuranceLevel, b.scheduledAt, validUntil);
    }

    /// @dev Authorized cancellation of a scheduled rotation.
    /// Requires the attester of the ACTIVE binding to be still authorized.
    function cancelScheduledRotation(bytes32 payeeId) external requireAttester() {
        PayeeEntry storage entry = _entries[payeeId];
        require(entry.registered, PayeeNotRegistered());
        require(_attesters[entry.activeBinding.attester].authorized, AttesterUnauthorized());
        require(entry.pendingVersion != 0, NoScheduledRotation());
        Binding storage pending = _versions[payeeId][entry.pendingVersion];
        require(pending.version == entry.pendingVersion, NoScheduledRotation());
        require(!pending.active, RotationActive());
        require(!pending.rotationCancelled, RotationAlreadyCancelled());
        pending.rotationCancelled = true;
        emit PayeeBindingCancelled(payeeId, pending.version, block.timestamp);
    }

    /// @dev Activate a scheduled rotation only after the actual timelock has elapsed.
    /// The attester that scheduled the rotation must still be authorized at activation time.
    /// Old-version invoices become invalid at settlement time because the router
    /// requires bindingVersion == activeBinding.version (prompt §6).
    function activateRotation(bytes32 payeeId) external {
        PayeeEntry storage entry = _entries[payeeId];
        require(entry.registered, PayeeNotRegistered());
        require(entry.pendingVersion != 0, NoScheduledRotation());
        Binding storage pending = _versions[payeeId][entry.pendingVersion];
        require(pending.version == entry.pendingVersion, NoScheduledRotation());
        require(!pending.active, RotationActive());
        require(!pending.rotationCancelled, RotationAlreadyCancelled());
        // SECURITY: revoking an attester also voids the rotations it scheduled. Activation is
        // permissionless, so without this check a revoked attester's pending rotation would still
        // go live after the timelock unless it was separately cancelled.
        require(_attesters[pending.attester].authorized, AttesterUnauthorized());
        require(block.timestamp >= pending.scheduledAt + TIMELOCK_SECS, TimelockNotElapsed());
        require(pending.validUntil > block.timestamp, "PayeeRegistry: new binding expired");

        // Mark the old active binding superseded in the append-only history.
        // (entry.activeBinding is a copy; the history slot is authoritative.)
        Binding storage historyOld = _versions[payeeId][entry.activeVersion];
        historyOld.supersededAt = block.timestamp;
        pending.active = true;
        entry.activeBinding = pending;
        entry.activeVersion = pending.version;
        entry.nextVersion = pending.version;
        entry.pendingVersion = 0;

        emit PayeeBindingActivated(
            payeeId,
            entry.activeBinding.version,
            entry.activeBinding.payout,
            entry.activeBinding.signer,
            entry.activeBinding.assuranceLevel,
            block.timestamp
        );
    }

    // ── Reads ───────────────────────────────────────────────────────────────

    function getActiveBinding(bytes32 payeeId) external view returns (Binding memory) {
        require(_entries[payeeId].registered, PayeeNotRegistered());
        return _entries[payeeId].activeBinding;
    }

    function getBinding(bytes32 payeeId, uint256 version) external view returns (Binding memory) {
        PayeeEntry storage entry = _entries[payeeId];
        require(entry.registered, PayeeNotRegistered());
        require(version != 0 && version <= entry.nextVersion, "PayeeRegistry: unknown binding version");
        return _versions[payeeId][version];
    }

    function isBindingActive(bytes32 payeeId) external view returns (bool) {
        return _entries[payeeId].registered && _entries[payeeId].activeBinding.active;
    }

    function pendingVersion(bytes32 payeeId) external view returns (uint256) {
        return _entries[payeeId].pendingVersion;
    }

    function isRegistered(bytes32 payeeId) external view returns (bool) {
        return _entries[payeeId].registered;
    }

    // ── Internal ────────────────────────────────────────────────────────────

    function _validateBindingParams(
        address payout,
        address signer,
        uint8 assuranceLevel,
        uint256 validFrom,
        uint256 validUntil
    ) private view {
        require(payout != address(0), InvalidPayout());
        require(signer != address(0), InvalidSigner());
        require(assuranceLevel <= uint8(Assurance.L3), AssuranceLevelInvalid());
        require(validUntil > block.timestamp, InvalidValidityWindow());
        if (validFrom != 0) {
            require(validFrom <= validUntil, InvalidValidityWindow());
        }
    }
}
