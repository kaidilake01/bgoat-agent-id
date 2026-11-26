// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ISubscriptionRouter} from "./SubscriptionToken.sol";
import {BgoatPresaleToken} from "./BgoatPresaleToken.sol";

/// @notice Creates a fixed BGOAT token bound to the calling presale.
contract BgoatPresaleIssuer {
    function issue(address administrator, ISubscriptionRouter router) external returns (BgoatPresaleToken) {
        return new BgoatPresaleToken(router, administrator, msg.sender);
    }
}
