// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SubscriptionSale} from "./SubscriptionSale.sol";
import {ISubscriptionRouter, SubscriptionToken} from "./SubscriptionToken.sol";
import {SubscriptionAgents} from "./SubscriptionAgents.sol";
import {SubscriptionSaleDeployer} from "./SubscriptionSaleDeployer.sol";
import {AutomaticLPRewards} from "./AutomaticLPRewards.sol";
import {IRewardCampaign} from "./SubscriptionRewards.sol";

import {ISubscriptionReferrals} from "./ISubscriptionReferrals.sol";

/// @notice Immutable factory for public Mint campaigns with automatic initial liquidity.
contract SubscriptionFactory {
    ISubscriptionRouter public immutable router;
    ISubscriptionReferrals public immutable referralBook;
    address public immutable feeWallet;
    address public immutable agentIdentity;
    SubscriptionSaleDeployer public immutable saleDeployer;
    mapping(address => bool) public isCampaign;
    mapping(address => address) public creatorOf;
    mapping(address => address) public campaignForToken;
    address[] public campaignAt;
    struct Profile { string description; string website; string logo; }
    mapping(address => Profile) private profiles;

    error InvalidCampaign();
    error ReferralBookNotLinked();
    event CampaignCreated(address indexed campaign, address indexed creator, uint32 shares, string symbol);

    constructor(ISubscriptionRouter router_, address feeWallet_, address agentIdentity_, SubscriptionSaleDeployer saleDeployer_, ISubscriptionReferrals referralBook_) {
        if (address(router_).code.length == 0 || feeWallet_ == address(0) || !SubscriptionAgents.validIdentity(agentIdentity_)
            || address(saleDeployer_).code.length == 0) revert InvalidCampaign();
        if (address(referralBook_).code.length == 0) revert InvalidCampaign();
        referralBook = referralBook_;
        router = router_;
        feeWallet = feeWallet_;
        agentIdentity = agentIdentity_;
        saleDeployer = saleDeployer_;
    }

    uint8 public constant lpMiningVersion = 2;
    uint32 public constant TEST_TIER = 1;
    uint32 private constant TEST_SHARES = 2;
    uint256 private constant TEST_PRICE = 0.00005 ether;

    function testMintTerms() external pure returns (uint32 tier, uint32 shares, uint256 priceWei) {
        return (TEST_TIER, TEST_SHARES, TEST_PRICE);
    }

    function creationEnabled() public view returns (bool) {
        return address(referralBook.publicFactory()) == address(this);
    }

    function createCampaign(SubscriptionSale.Terms calldata terms, SubscriptionToken.TaxConfig calldata tax)
        external returns (address campaign)
    {
        return _create(terms, tax, Profile("", "", ""), 0);
    }

    function createWithProfile(
        SubscriptionSale.Terms calldata terms, SubscriptionToken.TaxConfig calldata tax, Profile calldata profile, uint32 tier
    ) external returns (address campaign) {
        return _create(terms, tax, profile, tier);
    }

    function _create(SubscriptionSale.Terms calldata terms, SubscriptionToken.TaxConfig memory tax, Profile memory profile, uint32 tier)
        private returns (address campaign)
    {
        if (!creationEnabled()) revert ReferralBookNotLinked();
        if (tax.miningRewards != address(0) || tier > TEST_TIER || (tier == TEST_TIER && terms.shareCap != TEST_SHARES)
            || (tax.miningShare != 0 && tax.buyBps == 0 && tax.sellBps == 0)
            || _platformSymbol(terms.symbol) || bytes(terms.name).length > 64
            || bytes(terms.symbol).length > 16 || bytes(profile.description).length > 480 || bytes(profile.logo).length > 240
            || bytes(profile.website).length > 240 || terms.supply != 1_000_000_000 ether || terms.subscriptionBps != 7_000
            || terms.walletCap != (terms.shareCap < 50 ? terms.shareCap : 50)) revert InvalidCampaign();
        AutomaticLPRewards rewards;
        bool settlesPoolFees = (tax.miningShare != 0 || tax.liquidityShare != 0)
            && (tax.buyBps != 0 || tax.sellBps != 0);
        if (settlesPoolFees) {
            rewards = new AutomaticLPRewards();
            tax.miningRewards = address(rewards);
        }
        SubscriptionSale sale = saleDeployer.deploy(terms, tax, router, msg.sender, feeWallet, agentIdentity, referralBook,
            tier == TEST_TIER ? TEST_PRICE : 0);
        campaign = address(sale);
        if (settlesPoolFees) rewards.bind(IRewardCampaign(campaign));
        isCampaign[campaign] = true;
        creatorOf[campaign] = msg.sender;
        campaignForToken[address(sale.token())] = campaign;
        campaignAt.push(campaign);
        profiles[campaign] = profile;
        emit CampaignCreated(campaign, msg.sender, terms.shareCap, terms.symbol);
    }

    function _platformSymbol(string calldata symbol) private pure returns (bool) {
        bytes calldata characters = bytes(symbol);
        bytes memory reserved = "bgoat";
        if (characters.length != reserved.length) return false;
        for (uint256 i; i < reserved.length; ++i) {
            if ((uint8(characters[i]) | 0x20) != uint8(reserved[i])) return false;
        }
        return true;
    }

    function campaignCount() external view returns (uint256) { return campaignAt.length; }
    function profileOf(address campaign) external view returns (Profile memory) { return profiles[campaign]; }
}
