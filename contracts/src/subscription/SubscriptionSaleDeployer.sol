// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SubscriptionSale} from "./SubscriptionSale.sol";
import {SubscriptionAutomaticSale} from "./SubscriptionAutomaticSale.sol";
import {SubscriptionAutomaticTokenDeployer} from "./SubscriptionAutomaticTokenDeployer.sol";
import {ISubscriptionRouter, SubscriptionToken} from "./SubscriptionToken.sol";

import {ISubscriptionReferrals} from "./ISubscriptionReferrals.sol";

/// @notice Keeps sale creation bytecode out of the public directory/factory.
contract SubscriptionSaleDeployer {
    SubscriptionAutomaticTokenDeployer public immutable tokenDeployer = new SubscriptionAutomaticTokenDeployer();

    function deploy(
        SubscriptionSale.Terms calldata terms,
        SubscriptionToken.TaxConfig calldata tax,
        ISubscriptionRouter router,
        address administrator,
        address feeWallet,
        address agentIdentity,
        ISubscriptionReferrals referrals,
        uint256 unitPrice
    ) external returns (SubscriptionSale) {
        return new SubscriptionAutomaticSale(terms, tax, router, administrator, feeWallet, agentIdentity, referrals, tokenDeployer, unitPrice);
    }
}
