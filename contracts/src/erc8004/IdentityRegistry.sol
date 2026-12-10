// SPDX-License-Identifier: MIT
// IdentityRegistry — ERC-8004 ("Trustless Agents") Identity Registry.
//
// Added 2026-12-05 by Jennifer (Claude Code) to resolve independent-review
// finding PAY-03: the official Aevum V2 starter guide §8 names ERC-8004 as
// required for the Confirmation-of-Payee flow, and the candidate previously used
// only its own PayeeRegistry. This is the reviewed integration option of PAY-03.
//
// Scope: the ERC-8004 *Identity Registry* — the component a Confirmation-of-Payee
// flow needs (on-chain agent identity + controlling wallet). The Reputation and
// Validation registries are optional ERC-8004 trust components and are out of
// scope for identity confirmation; see docs/ERC8004_INTEGRATION.md.
//
// Spec reference: https://eips.ethereum.org/EIPS/eip-8004 (Draft, read 2026-12-05).
// The agentWallet EIP-712 typed-data layout is a spec-faithful interpretation
// (the ERC fixes the mechanism — EIP-712 for EOAs / ERC-1271 for contracts — and
// this contract pins a concrete typehash); it is flagged for independent review.
//
// Requires (per spec): EIP-155 (chain id, via EIP-712 domain), EIP-712, ERC-721
// (base + URIStorage), ERC-1271 (contract-wallet signatures, via SignatureChecker).

pragma solidity ^0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC721URIStorage} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";

contract IdentityRegistry is ERC721URIStorage, EIP712 {
    /// @notice One arbitrary metadata key/value, as the spec's register() overload takes.
    struct MetadataEntry {
        string metadataKey;
        bytes metadataValue;
    }

    // ── Events (ERC-8004 Identity Registry) ─────────────────────────────────
    event Registered(uint256 indexed agentId, string agentURI, address indexed owner);
    event URIUpdated(uint256 indexed agentId, string newURI, address indexed updatedBy);
    event MetadataSet(
        uint256 indexed agentId,
        string indexed indexedMetadataKey,
        string metadataKey,
        bytes metadataValue
    );

    // ── Errors ───────────────────────────────────────────────────────────────
    error NotAuthorized();
    error ReservedMetadataKey();
    error SignatureExpired();
    error InvalidWalletSignature();
    error ZeroWallet();

    /// @dev Reserved metadata key: the agent's controlling wallet. Set to the
    /// owner at registration; changed only via setAgentWallet() (signed by the new
    /// wallet); cleared on transfer. Never writable through setMetadata/register.
    bytes32 private constant _AGENT_WALLET_KEY = keccak256(bytes("agentWallet"));
    string private constant _AGENT_WALLET_KEY_STR = "agentWallet";

    bytes32 private constant _SET_AGENT_WALLET_TYPEHASH =
        keccak256("SetAgentWallet(uint256 agentId,address owner,address newWallet,uint256 nonce,uint256 deadline)");

    /// @dev agentId is assigned incrementally; ids start at 1 (0 means "none").
    uint256 private _lastAgentId;

    /// @dev agentId => keccak256(metadataKey) => value.
    mapping(uint256 => mapping(bytes32 => bytes)) private _metadata;

    /// @dev agentId => next setAgentWallet nonce. Consumed on every successful
    /// setAgentWallet and bumped on transfer and unset, so an EIP-712 authorization
    /// is single-use and cannot be replayed across an ownership change or after an
    /// unset.
    mapping(uint256 => uint256) private _walletNonce;

    constructor() ERC721("ERC-8004 Trustless Agent", "AGENT") EIP712("ERC-8004 Identity Registry", "1") {}

    // ── Registration ─────────────────────────────────────────────────────────

    /// @notice Register with an agentURI and arbitrary metadata. Mints a fresh
    /// agentId (ERC-721 tokenId) to the caller and seeds agentWallet = caller.
    function register(string calldata agentURI_, MetadataEntry[] calldata metadata_)
        external
        returns (uint256 agentId)
    {
        return _register(agentURI_, metadata_);
    }

    /// @notice Register with only an agentURI.
    function register(string calldata agentURI_) external returns (uint256 agentId) {
        MetadataEntry[] memory none = new MetadataEntry[](0);
        return _register(agentURI_, none);
    }

    /// @notice Register with no agentURI (set later via setAgentURI()).
    function register() external returns (uint256 agentId) {
        MetadataEntry[] memory none = new MetadataEntry[](0);
        return _register("", none);
    }

    function _register(string memory agentURI_, MetadataEntry[] memory metadata_)
        private
        returns (uint256 agentId)
    {
        agentId = ++_lastAgentId;
        // _mint (not _safeMint): no ERC-721 receiver callback, so registration cannot be
        // re-entered before the agentWallet seed is written below — the "cleared on transfer"
        // invariant holds even when the registrant is a contract (checks-effects-interactions).
        // A contract that cannot receive is still the token owner and can transferFrom it.
        _mint(_msgSender(), agentId);
        if (bytes(agentURI_).length != 0) {
            _setTokenURI(agentId, agentURI_);
        }
        // Reserved key: agentWallet := owner (the registrant).
        _writeAgentWallet(agentId, _msgSender());
        for (uint256 i = 0; i < metadata_.length; ++i) {
            bytes32 k = keccak256(bytes(metadata_[i].metadataKey));
            if (k == _AGENT_WALLET_KEY) revert ReservedMetadataKey();
            _metadata[agentId][k] = metadata_[i].metadataValue;
            emit MetadataSet(agentId, metadata_[i].metadataKey, metadata_[i].metadataKey, metadata_[i].metadataValue);
        }
        emit Registered(agentId, agentURI_, _msgSender());
    }

    // ── agentURI ───────────────────────────────────────────────────────────

    function setAgentURI(uint256 agentId, string calldata newURI) external {
        _requireOwnerOrApproved(agentId);
        _setTokenURI(agentId, newURI);
        emit URIUpdated(agentId, newURI, _msgSender());
    }

    /// @notice ERC-8004 alias for the ERC-721 tokenURI.
    function agentURI(uint256 agentId) external view returns (string memory) {
        return tokenURI(agentId);
    }

    // ── Metadata ──────────────────────────────────────────────────────────

    function getMetadata(uint256 agentId, string calldata metadataKey) external view returns (bytes memory) {
        return _metadata[agentId][keccak256(bytes(metadataKey))];
    }

    function setMetadata(uint256 agentId, string calldata metadataKey, bytes calldata metadataValue) external {
        _requireOwnerOrApproved(agentId);
        bytes32 k = keccak256(bytes(metadataKey));
        if (k == _AGENT_WALLET_KEY) revert ReservedMetadataKey();
        _metadata[agentId][k] = metadataValue;
        emit MetadataSet(agentId, metadataKey, metadataKey, metadataValue);
    }

    // ── agentWallet (reserved) ───────────────────────────────────────────────

    function getAgentWallet(uint256 agentId) public view returns (address) {
        bytes memory v = _metadata[agentId][_AGENT_WALLET_KEY];
        if (v.length == 0) return address(0);
        return abi.decode(v, (address));
    }

    /// @notice Change the controlling wallet. The CALLER must own/operate the
    /// agent, and the NEW wallet must itself authorize the change with an EIP-712
    /// signature (EOA via ECDSA, or contract via ERC-1271) — so a wallet cannot be
    /// bound to an agent without that wallet's consent.
    /// @dev The signed payload binds the agent's CURRENT `owner` and a per-agent
    /// `nonce` (as well as `newWallet` and `deadline`). The nonce is consumed on
    /// success and bumped on transfer and unset, so each authorization is SINGLE-USE:
    /// it cannot be replayed after an ownership change, after an unset, or to undo a
    /// later change. A binding therefore always needs a fresh signature over the
    /// current (owner, nonce) — read it from walletNonce(agentId). `deadline` still
    /// bounds how long an unused signature stays valid. (Closes the independent-review
    /// finding on cross-transfer EIP-712 replay.)
    function setAgentWallet(uint256 agentId, address newWallet, uint256 deadline, bytes calldata signature)
        external
    {
        address owner_ = _requireOwned(agentId);
        if (!_isAuthorized(owner_, _msgSender(), agentId)) revert NotAuthorized();
        if (newWallet == address(0)) revert ZeroWallet();
        if (block.timestamp > deadline) revert SignatureExpired();
        uint256 nonce = _walletNonce[agentId];
        bytes32 digest = _hashTypedDataV4(
            keccak256(abi.encode(_SET_AGENT_WALLET_TYPEHASH, agentId, owner_, newWallet, nonce, deadline))
        );
        if (!SignatureChecker.isValidSignatureNow(newWallet, digest, signature)) revert InvalidWalletSignature();
        unchecked {
            _walletNonce[agentId] = nonce + 1; // consume: this authorization is now single-use
        }
        _writeAgentWallet(agentId, newWallet);
    }

    function unsetAgentWallet(uint256 agentId) external {
        _requireOwnerOrApproved(agentId);
        delete _metadata[agentId][_AGENT_WALLET_KEY];
        unchecked {
            ++_walletNonce[agentId]; // invalidate any outstanding setAgentWallet authorization
        }
        emit MetadataSet(agentId, _AGENT_WALLET_KEY_STR, _AGENT_WALLET_KEY_STR, "");
    }

    function _writeAgentWallet(uint256 agentId, address wallet) private {
        bytes memory encoded = abi.encode(wallet);
        _metadata[agentId][_AGENT_WALLET_KEY] = encoded;
        emit MetadataSet(agentId, _AGENT_WALLET_KEY_STR, _AGENT_WALLET_KEY_STR, encoded);
    }

    // ── Introspection ─────────────────────────────────────────────────────

    /// @notice Highest agentId issued so far (also the count of registrations).
    function totalAgents() external view returns (uint256) {
        return _lastAgentId;
    }

    /// @notice Current setAgentWallet nonce for an agent. A setAgentWallet signature
    /// must be made over this value; it increments on every set, transfer and unset.
    function walletNonce(uint256 agentId) external view returns (uint256) {
        return _walletNonce[agentId];
    }

    // ── Internal ──────────────────────────────────────────────────────────

    function _requireOwnerOrApproved(uint256 agentId) private view {
        address owner_ = _requireOwned(agentId);
        if (!_isAuthorized(owner_, _msgSender(), agentId)) revert NotAuthorized();
    }

    /// @dev Clear the reserved agentWallet on every transfer (spec: agentWallet is
    /// cleared on transfer), a self-transfer included, so the controlling wallet is
    /// never carried across a transferFrom and must be re-established by the holder.
    /// Mint (from == 0) seeds it in _register; burn (to == 0) drops the token. Each
    /// transfer also bumps the wallet nonce, invalidating any outstanding
    /// setAgentWallet authorization that predates the transfer.
    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        address from = super._update(to, tokenId, auth);
        if (from != address(0) && to != address(0)) {
            if (_metadata[tokenId][_AGENT_WALLET_KEY].length != 0) {
                delete _metadata[tokenId][_AGENT_WALLET_KEY];
                emit MetadataSet(tokenId, _AGENT_WALLET_KEY_STR, _AGENT_WALLET_KEY_STR, "");
            }
            unchecked {
                ++_walletNonce[tokenId];
            }
        }
        return from;
    }
}
