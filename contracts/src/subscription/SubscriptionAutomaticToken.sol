// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ISubscriptionRouter, SubscriptionToken} from "./SubscriptionToken.sol";
import {IV2Factory} from "../Interfaces.sol";

/// @notice Mint delivers tokens to the buyer; only the sale can recall tokens for pre-sellout refunds.
contract SubscriptionAutomaticToken is SubscriptionToken {
    error TransfersLocked();

    bool private initialLiquidityEnabled;

    constructor(string memory name_, string memory symbol_, uint256 supply, address administrator, ISubscriptionRouter router_, address feeWallet, TaxConfig memory tax_, address issuingSale)
        SubscriptionToken(name_, symbol_, supply, administrator, router_, feeWallet, tax_, issuingSale)
    {
        if (tax_.wallet == address(this)) revert InvalidTaxConfig();
        _transferOwnership(address(0));
    }

    function _authorizeSettlement() internal view override {
        if (msg.sender != tax.miningRewards) revert InvalidSettlement();
    }

    function _distributeTradeFee(address from, uint256 fee) internal override {
        TaxConfig memory config = tax;
        uint256 poolShare = config.liquidityShare + config.miningShare;
        uint256 pooled = fee * poolShare / 10_000;
        uint256 burned = fee * config.burnShare / 10_000;
        if (config.walletShare == 0) {
            if (config.burnShare != 0) burned = fee - pooled;
            else pooled = fee;
        }
        _creditTradeFee(from, config.wallet, fee - pooled - burned);
        _creditTradeFee(from, DEAD, burned);
        _creditTradeFee(from, address(this), pooled);
    }

    function settlementTax() public view override returns (TaxConfig memory config) {
        config = tax;
        uint256 share = config.liquidityShare + config.miningShare;
        if (share != 0) {
            config.liquidityShare = uint16(uint256(config.liquidityShare) * 10_000 / share);
            config.miningShare = 10_000 - config.liquidityShare;
        }
        config.burnShare = 0;
        config.walletShare = 0;
    }

    function enableInitialLiquidity() external {
        if (msg.sender != sale) revert TransfersLocked();
        initialLiquidityEnabled = true;
    }

    function balanceOf(address account) public view override returns (uint256) {
        // The canonical V2 pair must initialize reserves in the sale's atomic settlement.
        if (!initialLiquidityEnabled && msg.sender == account
            && account == IV2Factory(router.factory()).getPair(address(this), router.WETH())) revert TransfersLocked();
        return super.balanceOf(account);
    }

    function returnForRefund(address buyer, uint256 amount) external {
        if (msg.sender != sale || pair != address(0)) revert TransfersLocked();
        _transfer(buyer, sale, amount);
    }

    function _update(address from, address to, uint256 amount) internal override {
        if (amount != 0 && pair == address(0) && from != address(0) && from != sale && (msg.sender != sale || to != sale)) revert TransfersLocked();
        super._update(from, to, amount);
    }
}
