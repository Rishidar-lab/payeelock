// SPDX-License-Identifier: MIT
// PayeeLockCanary — read-only on-chain feasibility canary (prompt §15, §16).
// Deploys on Aevum Testnet as a disposable probe. Calls into the deployed contracts
// via eth_call — no side effects, no custody. Original implementation by Liena.

pragma solidity ^0.8.28;

import {PayeeRegistry} from "./PayeeRegistry.sol";
import {PaymentRouter} from "./PaymentRouter.sol";

interface ITokenMetadataLike {
    function symbol() external view returns (string memory);
    function decimals() external view returns (uint8);
    function totalSupply() external view returns (uint256);
}

contract PayeeLockCanary {
    // NOTE: local metadata interface (OZ v5.7 IERC20 no longer declares symbol()/decimals()).
    address public immutable router;
    address public immutable registry;
    address public immutable token;

    constructor(address router_, address registry_, address token_) {
        router = router_;
        registry = registry_;
        token = token_;
    }

    function chainId() external view returns (uint256) {
        return block.chainid;
    }

    function routerChainId() external view returns (uint256) {
        return PaymentRouter(router).chainId();
    }

    function routerDigest(PaymentRouter.Invoice calldata invoice) external view returns (bytes32) {
        return PaymentRouter(router).digestInvoice(invoice);
    }

    function tokenInfo()
        external
        view
        returns (string memory symbol, uint8 decimals, uint256 totalSupply)
    {
        ITokenMetadataLike t = ITokenMetadataLike(token);
        return (t.symbol(), t.decimals(), t.totalSupply());
    }

    function attesterRecord(address a)
        external
        view
        returns (bool authorized, uint256 authorizedAt, uint256 revokedAt)
    {
        return PayeeRegistry(registry).attesterRecord(a);
    }

    function isSettled(bytes32 digest) external view returns (bool) {
        return PaymentRouter(router).isSettled(digest);
    }
}
