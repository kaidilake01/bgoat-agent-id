// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SubscriptionSale} from "./SubscriptionSale.sol";
import {ISubscriptionRouter, SubscriptionToken} from "./SubscriptionToken.sol";
import {SubscriptionAutomaticToken} from "./SubscriptionAutomaticToken.sol";
import {SubscriptionAutomaticTokenDeployer} from "./SubscriptionAutomaticTokenDeployer.sol";

import {ISubscriptionReferrals} from "./ISubscriptionReferrals.sol";

/// @notice Public Mint delivers tokens immediately and unlocks referral claims at atomic settlement.
contract SubscriptionAutomaticSale is SubscriptionSale {
    ISubscriptionReferrals private immutable referrals;
    uint256 private immutable unitPrice;

    function NORMAL_PRICE() public view override returns (uint256) { return unitPrice; }

    constructor(Terms memory terms_, SubscriptionToken.TaxConfig memory tax_, ISubscriptionRouter router_,
        address administrator, address feeWallet_, address agentIdentity_, ISubscriptionReferrals referrals_,
        SubscriptionAutomaticTokenDeployer tokenDeployer, uint256 testUnitPrice)
        SubscriptionSale(terms_, tax_, router_, administrator, feeWallet_, agentIdentity_, true)
    {
        referrals = referrals_;
        unitPrice = testUnitPrice == 0 ? super.NORMAL_PRICE() : testUnitPrice;
        token = tokenDeployer.issue(terms_.name, terms_.symbol, terms_.supply, administrator, router_, feeWallet_, tax_);
        _transferOwnership(address(0));
    }

    function referrerOf(address buyer) public view override returns (address) { return referrals.referrerOf(buyer); }
    function canInvite(address inviter) public view override returns (bool) { return referrals.canInvite(inviter); }
    function canBindInviter(address buyer, address inviter) public view override returns (bool) { return referrals.canBindInviter(buyer, inviter); }
    function _recordPurchaseReferral(address buyer, address inviter, uint32 shares) internal override returns (address) {
        return referrals.recordPublicPosition(buyer, inviter, shares, 0);
    }

    function _readyAt() internal view override returns (uint256) { return lockedAt; }

    function _deliverPurchase(address buyer, uint32 shares) internal override {
        claimedShares += shares;
        if (!token.transfer(buyer, uint256(shares) * tokensPerShare)) revert TransferFailed();
    }

    function _returnRefundedTokens(address buyer, uint32 shares) internal override {
        referrals.recordPublicPosition(buyer, address(0), 0, shares);
        claimedShares -= shares;
        SubscriptionAutomaticToken(payable(address(token))).returnForRefund(buyer, uint256(shares) * tokensPerShare);
    }

    function _onSellout() internal override {
        SubscriptionAutomaticToken issued = SubscriptionAutomaticToken(payable(address(token)));
        issued.enableInitialLiquidity();
        _settleLiquidity(issued);
    }

    function finalize() external pure override { revert CannotSettle(); }

    function claimTokens() external pure override { revert NothingToClaim(); }

    function _referralsClaimable() internal view override returns (bool) { return pair != address(0); }
}
