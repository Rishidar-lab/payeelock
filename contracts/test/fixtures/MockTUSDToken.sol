// SPDX-License-Identifier: MIT
// MockTUSDToken — LOCAL-ONLY mock of the official tUSD8 for Foundry tests (prompt §16).
// Must be clearly labeled as local testing material. Original implementation by Liena.

pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {PaymentRouter} from "../../src/PaymentRouter.sol";

/// @dev Mock token mimicking the on-chain tUSD8 (name/symbol "tUSD8", 6 decimals).
///      Extra test hooks: transfer fee, paused, blacklist, decimals override,
///      reentrancy payload. LOCAL TESTS ONLY.
contract MockTUSDToken is ERC20 {
    uint8 public decimalsOverride; // 0 = 6 (matches on-chain tUSD8)
    uint256 public feeBps; // transfer fee (bps); fee-on-transfer behavior for router tests (§7 step 14)
    bool public paused;
    mapping(address => bool) public blacklisted;

    /// @notice Reentrancy test hook (LOCAL TESTS ONLY): during the next transfer,
    ///         the token calls router.payInvoice(invoice, signature) reentrantly.
    address private _reentrantTarget;
    PaymentRouter.Invoice private _reentrantInvoice;
    bytes private _reentrantSignature;

    constructor(string memory name_, string memory symbol_) ERC20(name_, symbol_) {}

    function decimals() public view override returns (uint8) {
        return decimalsOverride != 0 ? decimalsOverride : 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function transfer(address to, uint256 amount) public override returns (bool) {
        _applyFeeAndChecks(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        uint256 received = amount;
        if (feeBps > 0) {
            received = amount - (amount * feeBps) / 10_000;
        }
        _applyFeeAndChecks(from, to, received);
        _spendAllowance(from, msg.sender, received);
        return true;
    }

    /// @notice On transfer: if feeBps > 0, only `amount - fee` moves; fee vanishes.
    function _applyFeeAndChecks(address from, address to, uint256 received) private {
        require(!paused, "MockTUSDToken: paused");
        require(!blacklisted[from] && !blacklisted[to], "MockTUSDToken: blacklisted");
        require(received > 0, "MockTUSDToken: zero amount");
        // Reentrancy hook: an inner router call during the transfer reverts the
        // outer transfer (classic reentrancy probe).
        if (_reentrantTarget != address(0)) {
            PaymentRouter(_reentrantTarget).payInvoice(_reentrantInvoice, _reentrantSignature);
        }
        _transfer(from, to, received);
    }

    // ── Test hooks (LOCAL TESTS ONLY) ───────────────────────────────────────

    function setFeeBps(uint256 bps) external {
        feeBps = bps;
    }

    function setPaused(bool p) external {
        paused = p;
    }

    function blacklist(address a) external {
        blacklisted[a] = true;
    }

    function setDecimalsOverride(uint8 d) external {
        decimalsOverride = d;
    }

    function setReentrantCall(
        address target,
        PaymentRouter.Invoice memory invoice,
        bytes memory signature
    ) external {
        _reentrantTarget = target;
        _reentrantInvoice = invoice;
        _reentrantSignature = signature;
    }

    function clearReentrantCall() external {
        _reentrantTarget = address(0);
    }
}
