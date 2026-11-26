// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

interface ISubscriptionReferrals {
    function publicFactory() external view returns (ISubscriptionDirectory);
    function referrerOf(address buyer) external view returns (address);
    function canInvite(address inviter) external view returns (bool);
    function canBindInviter(address buyer, address inviter) external view returns (bool);
    function recordPublicPosition(address buyer, address inviter, uint32 added, uint32 removed) external returns (address);
}

interface ISubscriptionDirectory {
    function isCampaign(address sale) external view returns (bool);
    function referralBook() external view returns (ISubscriptionReferrals);
}
