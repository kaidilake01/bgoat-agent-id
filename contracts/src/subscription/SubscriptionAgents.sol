// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

library SubscriptionAgents {
    address private constant BINANCE_AGENT_ID = address(bytes20(hex"60b9262456de011f7d15a54cdd8c48baaa8b022f"));

    function validIdentity(address identity) internal view returns (bool) {
        return identity.code.length != 0 && (block.chainid != 56 || identity == BINANCE_AGENT_ID);
    }

    function holdsId(address identity, address account) internal view returns (bool) {
        if (account == address(0)) return false;
        // If the identity contract is temporarily unavailable, fail closed for the discount.
        try IERC721(identity).balanceOf{gas: 100_000}(account) returns (uint256 balance) {
            return balance != 0;
        } catch {
            return false;
        }
    }
}
