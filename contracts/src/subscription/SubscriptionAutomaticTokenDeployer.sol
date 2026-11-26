// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SubscriptionAutomaticToken} from "./SubscriptionAutomaticToken.sol";
import {ISubscriptionRouter, SubscriptionToken} from "./SubscriptionToken.sol";

/// @notice Keeps token creation bytecode out of the public campaign deployer.
contract SubscriptionAutomaticTokenDeployer {
    function issue(string calldata name_, string calldata symbol_, uint256 supply, address creator,
        ISubscriptionRouter router, address feeWallet, SubscriptionToken.TaxConfig calldata tax)
        external returns (SubscriptionAutomaticToken)
    {
        return new SubscriptionAutomaticToken(name_, symbol_, supply, creator, router, feeWallet, tax, msg.sender);
    }
}
