// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IV2Factory} from "../Interfaces.sol";
import {ISubscriptionRouter, SubscriptionToken} from "./SubscriptionToken.sol";

address constant BGOAT_TAX_RECIPIENT = 0xb4fAe01D5925b2ed454CB3817D9c208566528caC;

function bgoatTaxConfig() pure returns (SubscriptionToken.TaxConfig memory) {
    return SubscriptionToken.TaxConfig(200, 200, 0, 0, 0, 10_000, address(0), BGOAT_TAX_RECIPIENT);
}

interface IManualFundingStatus {
    function liquidityReleased() external view returns (bool);
}

/// @notice Fixed-supply BGOAT. The presale alone drives refunds and initial trading.
contract BgoatPresaleToken is SubscriptionToken {
    error TransfersLocked();

    address public immutable liquidityWallet;

    constructor(ISubscriptionRouter router_, address treasury, address issuingSale)
        SubscriptionToken("BGOAT", "BGOAT", 1_000_000_000 ether, treasury, router_, treasury, bgoatTaxConfig(), issuingSale)
    {
        liquidityWallet = treasury;
        _transferOwnership(address(0));
    }

    function _distributeTradeFee(address from, uint256 fee) internal override {
        _creditTradeFee(from, BGOAT_TAX_RECIPIENT, fee);
    }

    function returnForRefund(address buyer, uint256 amount) external {
        if (msg.sender != sale || pair != address(0)) revert TransfersLocked();
        _transfer(buyer, sale, amount);
    }

    function burn(uint256 amount) external {
        if (pair == address(0) || msg.sender == pair) revert TransfersLocked();
        _burn(msg.sender, amount);
    }

    function _update(address from, address to, uint256 amount) internal override {
        if (pair == address(0) && from != address(0) && from != sale && msg.sender != sale) {
            if (from != liquidityWallet || msg.sender != address(router) ||
                to != IV2Factory(router.factory()).getPair(address(this), router.WETH()) ||
                !IManualFundingStatus(sale).liquidityReleased()) revert TransfersLocked();
        }
        super._update(from, to, amount);
    }
}
