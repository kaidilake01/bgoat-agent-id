// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Ownable, Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IV2Factory, IV2Pair} from "../Interfaces.sol";
import {ISubscriptionRouter, SubscriptionToken, validateSubscriptionTax} from "./SubscriptionToken.sol";
import {SubscriptionAgents} from "./SubscriptionAgents.sol";

interface ISubscriptionPair is IV2Pair {
    function skim(address to) external;
    function balanceOf(address account) external view returns (uint256);
}

/// @notice Fixed-share BNB subscription. Each campaign has independent terms, orders and escrow.
contract SubscriptionSale is Ownable2Step, ReentrancyGuard {
    function NORMAL_PRICE() public view virtual returns (uint256) { return 0.01 ether; }
    function AGENT_PRICE() public view returns (uint256) {
        uint256 normal = NORMAL_PRICE();
        return normal - normal / 10;
    }
    uint256 public constant LOCK_DURATION = 30 minutes;
    address public constant DEAD = 0x000000000000000000000000000000000000dEaD;

    struct Terms {
        string name;
        string symbol;
        uint128 supply;
        uint32 shareCap;
        uint32 walletCap;
        uint16 subscriptionBps;
    }

    struct Order {
        uint32 shares;
        uint32 initialShares;
        uint96 unitPrice;
        uint96 unitReward;
    }

    struct Campaign {
        string name;
        string symbol;
        uint256 supply;
        uint256 shareCap;
        uint256 walletCap;
        uint256 tokensPerShare;
        uint256 poolTokens;
        uint256 soldShares;
        uint256 raised;
        uint256 referralReserve;
        uint256 lockedAt;
        uint256 readyAt;
        bool isOpen;
        address token;
        address pair;
    }

    error InvalidTerms();
    error SaleUnavailable();
    error InvalidShares();
    error InvalidPayment();
    error InvalidInviter();
    error AgentNotEligible();
    error StandardMintNotRefundable();
    error CannotSettle();
    error NothingToClaim();
    error TransferFailed();

    Terms internal terms;
    SubscriptionToken.TaxConfig private taxConfig;
    ISubscriptionRouter public router;
    address public feeWallet;
    uint256 public tokensPerShare;
    uint256 public poolTokens;
    uint256 public soldShares;
    uint256 public raised;
    uint256 public referralReserve;
    uint256 public lockedAt;
    uint256 public deferredServiceFee;
    bool public isOpen;
    SubscriptionToken public token;
    address public pair;
    address public agentIdentity;
    uint256 public claimedReferralTotal;
    uint256 public claimedShares;
    mapping(address => address) private boundInviter; // Original referrerOf mapping slot.
    mapping(address => address) private referralGroup;
    mapping(address => uint8) private referralRank;
    mapping(address => uint32) public sharesOf;
    mapping(address => uint256) public pendingReferral;
    mapping(address => uint256) public referralClaimedBy;
    mapping(address => bool) public tokensClaimed;
    mapping(address => Order[]) private orders;

    event SaleOpened();
    event InviterBound(address indexed buyer, address indexed inviter);
    event Purchased(address indexed buyer, uint256 indexed orderId, address indexed inviter, uint32 shares, uint256 paid, uint256 commission);
    event Refunded(address indexed buyer, uint256 indexed orderId, uint32 shares, uint256 amount, uint256 cancelledCommission);
    event SalesLocked(uint256 readyAt);
    event Settled(address indexed token, address indexed pair, uint256 bnbInPool, uint256 tokensInPool, uint256 serviceFee, uint256 reservedReferral);
    event TokensClaimed(address indexed buyer, uint256 amount);
    event ReferralClaimed(address indexed inviter, address indexed recipient, uint256 amount);
    event ServiceFeeDeferred(uint256 amount);

    constructor(Terms memory terms_, SubscriptionToken.TaxConfig memory tax_, ISubscriptionRouter router_, address administrator, address feeWallet_, address agentIdentity_, bool openImmediately)
        Ownable(administrator)
    {
        _configureSubscription(terms_, tax_, router_, feeWallet_, agentIdentity_, openImmediately);
    }

    function _configureSubscription(Terms memory terms_, SubscriptionToken.TaxConfig memory tax_, ISubscriptionRouter router_, address feeWallet_, address agentIdentity_, bool openImmediately) internal {
        if (bytes(terms_.name).length == 0 || bytes(terms_.symbol).length == 0 || terms_.shareCap == 0 || terms_.walletCap == 0
            || terms_.walletCap > terms_.shareCap || terms_.subscriptionBps == 0 || terms_.subscriptionBps >= 10_000
            || terms_.supply > type(uint112).max || terms_.supply % 1 ether != 0 || feeWallet_ == address(0) || feeWallet_ == address(this) || !SubscriptionAgents.validIdentity(agentIdentity_)
            || address(router_).code.length == 0 || router_.factory().code.length == 0 || router_.WETH().code.length == 0) revert InvalidTerms();
        validateSubscriptionTax(tax_);
        _setAllocation(terms_);
        taxConfig = tax_;
        router = router_;
        feeWallet = feeWallet_;
        agentIdentity = agentIdentity_;
        if (openImmediately) {
            isOpen = true;
            emit SaleOpened();
        }
    }

    function _setAllocation(Terms memory next) internal {
        uint256 wholeTokens = (uint256(next.supply) / 1 ether) * next.subscriptionBps / (10_000 * uint256(next.shareCap));
        if (wholeTokens == 0) revert InvalidTerms();
        terms = next;
        tokensPerShare = wholeTokens * 1 ether;
        poolTokens = next.supply - tokensPerShare * next.shareCap;
    }

    function open() external onlyOwner {
        if (isOpen) revert SaleUnavailable();
        isOpen = true;
        emit SaleOpened();
    }

    function eligibleAgent(address account) external view returns (bool) { return SubscriptionAgents.holdsId(agentIdentity, account); }

    function campaign() external view returns (Campaign memory) {
        return Campaign(terms.name, terms.symbol, terms.supply, terms.shareCap, terms.walletCap, tokensPerShare, poolTokens,
            soldShares, raised, referralReserve, lockedAt, _readyAt(), isOpen, address(token), pair);
    }

    function _readyAt() internal view virtual returns (uint256) {
        return lockedAt == 0 ? 0 : lockedAt + LOCK_DURATION;
    }

    function configuredTax() public view returns (SubscriptionToken.TaxConfig memory) { return taxConfig; }
    function orderCount(address buyer) external view returns (uint256) { return orders[buyer].length; }
    function orderAt(address buyer, uint256 id) external view returns (Order memory) { return orders[buyer][id]; }
    function agentOnlyRefunds() external pure returns (bool) { return true; }
    function referrerOf(address buyer) public view virtual returns (address) { return boundInviter[buyer]; }
    function canInvite(address inviter) public view virtual returns (bool) { return sharesOf[inviter] != 0; }
    function canBindInviter(address buyer, address inviter) public view virtual returns (bool) {
        return buyer != address(0) && referrerOf(buyer) == address(0) && canInvite(inviter) && _referralRoot(buyer) != _referralRoot(inviter);
    }

    /// @notice True while mints and eligible Agent Mint refunds are accepted.
    function saleActive() public view returns (bool) {
        return isOpen && lockedAt == 0;
    }

    /// @notice Whether `inviter` is a legal purchase argument for `buyer`, including a zero address (no referral).
    function canAcceptInviter(address buyer, address inviter) public view returns (bool) {
        address bound = referrerOf(buyer);
        if (bound != address(0)) return inviter == address(0) || inviter == bound;
        if (inviter == address(0)) return true;
        return canBindInviter(buyer, inviter);
    }

    /// @notice Read-only purchase preflight. `value` is the exact wei required when `ok` is true.
    function quotePurchase(address buyer, uint32 shares, bool agent, address inviter)
        external
        view
        returns (bool ok, bytes32 reason, uint256 value)
    {
        if (buyer == address(0)) return (false, "INVALID_BUYER", 0);
        if (!saleActive()) return (false, "SALE_CLOSED", 0);
        if (shares == 0 || uint256(sharesOf[buyer]) + shares > terms.walletCap || soldShares + shares > terms.shareCap) {
            return (false, "INVALID_SHARES", 0);
        }
        if (agent && !SubscriptionAgents.holdsId(agentIdentity, buyer)) return (false, "NOT_AGENT", 0);
        if (!canAcceptInviter(buyer, inviter)) return (false, "BAD_INVITER", 0);
        return (true, bytes32(0), (agent ? AGENT_PRICE() : NORMAL_PRICE()) * shares);
    }

    function purchase(uint32 shares, bool agent, address inviter) external payable nonReentrant {
        if (!isOpen || lockedAt != 0) revert SaleUnavailable();
        if (shares == 0 || uint256(sharesOf[msg.sender]) + shares > terms.walletCap || soldShares + shares > terms.shareCap) revert InvalidShares();
        if (agent && !SubscriptionAgents.holdsId(agentIdentity, msg.sender)) revert AgentNotEligible();
        uint256 unitPrice = agent ? AGENT_PRICE() : NORMAL_PRICE();
        if (msg.value != unitPrice * shares) revert InvalidPayment();

        inviter = _recordPurchaseReferral(msg.sender, inviter, shares);
        uint256 unitReward = inviter != address(0) && canInvite(inviter) ? unitPrice / 20 : 0;
        uint256 commission = unitReward * shares;
        pendingReferral[inviter] += commission;
        referralReserve += commission;
        raised += msg.value;
        soldShares += shares;
        sharesOf[msg.sender] += shares;
        uint256 orderId = orders[msg.sender].length;
        orders[msg.sender].push(Order(shares, shares, uint96(unitPrice), uint96(unitReward)));
        if (soldShares == terms.shareCap) {
            lockedAt = block.timestamp;
        }
        _deliverPurchase(msg.sender, shares);
        emit Purchased(msg.sender, orderId, inviter, shares, msg.value, commission);
        if (lockedAt != 0) {
            emit SalesLocked(_readyAt());
            _onSellout();
        }
    }

    function _recordPurchaseReferral(address buyer, address inviter, uint32) internal virtual returns (address) {
        address bound = referrerOf(buyer);
        if (bound != address(0)) {
            if (inviter != address(0) && inviter != bound) revert InvalidInviter();
            return bound;
        }
        if (inviter != address(0)) _bindInviter(buyer, inviter);
        return inviter;
    }

    function _deliverPurchase(address, uint32) internal virtual { }
    function _returnRefundedTokens(address, uint32) internal virtual { }
    function _onSellout() internal virtual { }

    function _referralRoot(address account) private view returns (address) {
        while (referralGroup[account] != address(0)) account = referralGroup[account];
        return account;
    }

    function _bindInviter(address buyer, address inviter) private {
        if (!canInvite(inviter)) revert InvalidInviter();
        address buyerRoot = _referralRoot(buyer);
        address inviterRoot = _referralRoot(inviter);
        if (buyerRoot == inviterRoot) revert InvalidInviter();
        // Each buyer contributes at most one directed edge. Joining distinct groups
        // preserves the referral forest. Rank bounds the number of storage reads.
        uint8 buyerRank = referralRank[buyerRoot];
        uint8 inviterRank = referralRank[inviterRoot];
        if (buyerRank > inviterRank) {
            referralGroup[inviterRoot] = buyerRoot;
        } else {
            referralGroup[buyerRoot] = inviterRoot;
            if (buyerRank == inviterRank) referralRank[inviterRoot] = inviterRank + 1;
        }
        boundInviter[buyer] = inviter;
        emit InviterBound(buyer, inviter);
    }

    function refund(uint256 orderId, uint32 shares) external nonReentrant {
        if (!isOpen || lockedAt != 0) revert SaleUnavailable();
        if (shares == 0 || orderId >= orders[msg.sender].length) revert InvalidShares();
        Order storage order = orders[msg.sender][orderId];
        if (shares > order.shares) revert InvalidShares();
        // Orders retain their original price. Standard and Agent prices are distinct on every supported tier.
        if (order.unitPrice != AGENT_PRICE()) revert StandardMintNotRefundable();
        uint256 amount = uint256(order.unitPrice) * shares;
        uint256 cancelled = uint256(order.unitReward) * shares;
        order.shares -= shares;
        sharesOf[msg.sender] -= shares;
        soldShares -= shares;
        raised -= amount;
        pendingReferral[referrerOf(msg.sender)] -= cancelled;
        referralReserve -= cancelled;
        _returnRefundedTokens(msg.sender, shares);
        _send(payable(msg.sender), amount);
        emit Refunded(msg.sender, orderId, shares, amount, cancelled);
    }

    function finalize() external virtual nonReentrant {
        if (lockedAt == 0 || block.timestamp < _readyAt() || address(token) != address(0)) revert CannotSettle();
        SubscriptionToken issued = new SubscriptionToken(terms.name, terms.symbol, terms.supply, owner(), router, feeWallet, taxConfig, address(this));
        _settleLiquidity(issued);
    }

    function _settleLiquidity(SubscriptionToken issued) internal {
        IV2Factory factory = IV2Factory(router.factory());
        address wrapped = router.WETH();
        address pool = factory.getPair(address(issued), wrapped);
        if (pool == address(0)) pool = factory.createPair(address(issued), wrapped);
        ISubscriptionPair poolToken = ISubscriptionPair(pool);
        if (poolToken.totalSupply() != 0) revert CannotSettle();
        poolToken.skim(DEAD);

        uint256 fee = raised / 10;
        uint256 bnbForPool = raised - referralReserve - fee;
        if (!issued.approve(address(router), poolTokens)) revert CannotSettle();
        (uint256 usedTokens, uint256 usedBNB, uint256 liquidity) = router.addLiquidityETH{value: bnbForPool}(
            address(issued), poolTokens, poolTokens, bnbForPool, DEAD, block.timestamp
        );
        if (usedTokens != poolTokens || usedBNB != bnbForPool || liquidity == 0 || poolToken.balanceOf(DEAD) < liquidity) revert CannotSettle();
        issued.openTrading(pool);
        token = issued;
        pair = pool;

        _payServiceFee(fee);
        emit Settled(address(issued), pool, bnbForPool, poolTokens, fee, referralReserve);
    }

    function _payServiceFee(uint256 fee) internal {
        (bool feeSent,) = payable(feeWallet).call{value: fee, gas: 30_000}("");
        if (!feeSent) {
            deferredServiceFee = fee;
            emit ServiceFeeDeferred(fee);
        }
    }

    function claimTokens() external virtual nonReentrant {
        if (address(token) == address(0)) revert SaleUnavailable();
        uint256 amount = uint256(sharesOf[msg.sender]) * tokensPerShare;
        if (amount == 0 || tokensClaimed[msg.sender]) revert NothingToClaim();
        tokensClaimed[msg.sender] = true;
        claimedShares += sharesOf[msg.sender];
        if (!token.transfer(msg.sender, amount)) revert TransferFailed();
        emit TokensClaimed(msg.sender, amount);
    }

    function claimReferral(address payable recipient) external nonReentrant {
        if (!_referralsClaimable()) revert SaleUnavailable();
        uint256 amount = pendingReferral[msg.sender];
        if (amount == 0) revert NothingToClaim();
        pendingReferral[msg.sender] = 0;
        claimedReferralTotal += amount;
        referralClaimedBy[msg.sender] += amount;
        _send(recipient, amount);
        emit ReferralClaimed(msg.sender, recipient, amount);
    }

    function _referralsClaimable() internal view virtual returns (bool) {
        return address(token) != address(0);
    }

    function withdrawServiceFee(address payable recipient) external nonReentrant {
        uint256 amount = deferredServiceFee;
        if (msg.sender != feeWallet || amount == 0) revert NothingToClaim();
        deferredServiceFee = 0;
        _send(recipient, amount);
    }

    function renounceOwnership() public view override onlyOwner { revert InvalidTerms(); }

    function _send(address payable recipient, uint256 amount) internal {
        if (recipient == address(0) || recipient == address(this)) revert TransferFailed();
        (bool sent,) = recipient.call{value: amount}("");
        if (!sent) revert TransferFailed();
    }

    receive() external payable {
        if (msg.sender != address(router)) revert TransferFailed();
    }
}
