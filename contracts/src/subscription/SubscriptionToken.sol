// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Ownable, Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IV2Factory, IV2Router} from "../Interfaces.sol";

interface ISubscriptionRouter is IV2Router {
    function addLiquidityETH(address token, uint256 desired, uint256 minToken, uint256 minBNB, address to, uint256 deadline)
        external payable returns (uint256 tokens, uint256 bnb, uint256 liquidity);

    function swapExactTokensForETHSupportingFeeOnTransferTokens(
        uint256 amountIn, uint256 amountOutMin, address[] calldata path, address to, uint256 deadline
    ) external;
}

function validateSubscriptionTax(SubscriptionToken.TaxConfig memory config) pure {
    if (config.buyBps > 500 || config.sellBps > 500 || config.wallet == address(0)
        || uint256(config.miningShare) + config.liquidityShare + config.burnShare + config.walletShare != 10_000
        || (config.miningShare != 0 && config.miningRewards == address(0))) revert SubscriptionToken.InvalidTaxConfig();
}

/// @notice Fixed-supply token. The primary BNB pair is set exactly once by the sale.
contract SubscriptionToken is ERC20, Ownable2Step, ReentrancyGuard {
    uint256 private constant BPS = 10_000;
    address public constant DEAD = 0x000000000000000000000000000000000000dEaD;

    struct TaxConfig {
        uint16 buyBps;
        uint16 sellBps;
        uint16 miningShare;
        uint16 liquidityShare;
        uint16 burnShare;
        uint16 walletShare;
        address miningRewards;
        address wallet;
    }

    error InvalidTaxConfig();
    error InvalidSettlement();
    error PaymentFailed();

    address public immutable sale;
    ISubscriptionRouter public immutable router;
    address public immutable miningFeeWallet;
    address public pair;
    TaxConfig public tax;
    mapping(address => uint256) public claimableBNB;
    uint256 public pendingLiquidityBNB;
    uint256 public pendingLiquidityTokens;
    uint256 public miningServiceFeesAccrued;
    bool private processingTax;

    event TradingOpened(address indexed pair);
    event TaxWalletChanged(address indexed previousWallet, address indexed newWallet);
    event TaxSettled(uint256 processedTokens, uint256 burnedTokens, uint256 addedTokens, uint256 addedBNB, uint256 miningBNB, uint256 miningServiceFee, uint256 walletBNB);
    event TaxBNBWithdrawn(address indexed wallet, address indexed recipient, uint256 amount);

    constructor(string memory name_, string memory symbol_, uint256 supply, address administrator, ISubscriptionRouter router_, address miningFeeWallet_, TaxConfig memory tax_, address issuingSale)
        ERC20(name_, symbol_) Ownable(administrator)
    {
        validateSubscriptionTax(tax_);
        sale = issuingSale;
        router = router_;
        miningFeeWallet = miningFeeWallet_;
        tax = tax_;
        _mint(issuingSale, supply);
    }

    function openTrading(address pair_) external {
        if (msg.sender != sale || pair != address(0) || pair_ == address(0)
            || pair_ != IV2Factory(router.factory()).getPair(address(this), router.WETH())) revert InvalidSettlement();
        pair = pair_;
        emit TradingOpened(pair_);
    }

    function setTaxWallet(address wallet) external onlyOwner nonReentrant {
        if (wallet == address(0) || wallet == address(this)) revert InvalidTaxConfig();
        emit TaxWalletChanged(tax.wallet, wallet);
        tax.wallet = wallet;
    }

    function renounceOwnership() public pure override { revert InvalidTaxConfig(); }

    function _update(address from, address to, uint256 amount) internal virtual override {
        address pool = pair;
        bool protocolTransfer = processingTax && (from == address(this) || to == address(this));
        if (pool != address(0) && !protocolTransfer) {
            uint256 fee = amount * (from == pool ? tax.buyBps : to == pool ? tax.sellBps : 0) / BPS;
            if (fee != 0) {
                _distributeTradeFee(from, fee);
                amount -= fee;
            }
        }
        super._update(from, to, amount);
    }

    function _distributeTradeFee(address from, uint256 fee) internal virtual {
        _creditTradeFee(from, address(this), fee);
    }

    function _creditTradeFee(address from, address recipient, uint256 amount) internal {
        if (amount != 0) super._update(from, recipient, amount);
    }

    function settlementTax() public view virtual returns (TaxConfig memory) { return tax; }

    /// @notice Settle a batch of accrued fees. BNB is credited to the configured destinations.
    function settleTax(uint256 amount, uint256 minBNBOut, uint256 minLiquidityTokens, uint256 minLiquidityBNB, uint256 deadline)
        external nonReentrant
    {
        _authorizeSettlement();
        if (pair == address(0) || amount == 0 || amount > balanceOf(address(this)) - pendingLiquidityTokens || deadline < block.timestamp) revert InvalidSettlement();
        TaxConfig memory config = settlementTax();
        uint256 burnTokens = amount * config.burnShare / BPS;
        uint256 liquidityTokens = amount * config.liquidityShare / (BPS * 2);
        if (burnTokens != 0) super._update(address(this), DEAD, burnTokens);
        uint256 swapTokens = amount - burnTokens - liquidityTokens;
        if (swapTokens == 0) {
            emit TaxSettled(amount, burnTokens, 0, 0, 0, 0, 0);
            return;
        }

        uint256 bnbOut = _swapTax(swapTokens, minBNBOut, deadline);
        uint256 liquidityBNB = bnbOut * liquidityTokens / swapTokens;
        uint256 miningBNB = bnbOut * (amount * config.miningShare / BPS) / swapTokens;
        uint256 addedTokens = 0;
        uint256 addedBNB = 0;
        if (liquidityTokens != 0 && liquidityBNB != 0) {
            (addedTokens, addedBNB) = _addTaxLiquidity(
                pendingLiquidityTokens + liquidityTokens, pendingLiquidityBNB + liquidityBNB, minLiquidityTokens, minLiquidityBNB, deadline
            );
        }
        // V2 may consume less than desired on one side. Both remainders stay reserved for LP.
        pendingLiquidityTokens = pendingLiquidityTokens + liquidityTokens - addedTokens;
        pendingLiquidityBNB = pendingLiquidityBNB + liquidityBNB - addedBNB;
        uint256 walletBNB = bnbOut - liquidityBNB - miningBNB;
        if (config.walletShare == 0) {
            if (config.miningShare != 0) { miningBNB += walletBNB; walletBNB = 0; }
            else { pendingLiquidityBNB += walletBNB; walletBNB = 0; }
        }
        uint256 miningFee = miningBNB / 10;
        if (miningBNB != 0) {
            claimableBNB[config.miningRewards] += miningBNB - miningFee;
            claimableBNB[miningFeeWallet] += miningFee;
            miningServiceFeesAccrued += miningFee;
        }
        if (walletBNB != 0) claimableBNB[config.wallet] += walletBNB;
        emit TaxSettled(amount, burnTokens, addedTokens, addedBNB, miningBNB, miningFee, walletBNB);
    }

    function _authorizeSettlement() internal view virtual { _checkOwner(); }

    function _swapTax(uint256 amount, uint256 minBNBOut, uint256 deadline) private returns (uint256 bnbOut) {
        if (minBNBOut == 0) revert InvalidSettlement();
        uint256 balanceBefore = address(this).balance;
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = router.WETH();
        processingTax = true;
        _approve(address(this), address(router), amount);
        router.swapExactTokensForETHSupportingFeeOnTransferTokens(amount, minBNBOut, path, address(this), deadline);
        _approve(address(this), address(router), 0);
        processingTax = false;
        bnbOut = address(this).balance - balanceBefore;
        if (bnbOut < minBNBOut) revert InvalidSettlement();
    }

    function _addTaxLiquidity(uint256 tokens, uint256 bnb, uint256 minTokens, uint256 minBNB, uint256 deadline)
        private returns (uint256 tokensUsed, uint256 bnbUsed)
    {
        if (minTokens == 0 || minBNB == 0) revert InvalidSettlement();
        uint256 lpBefore = IERC20(pair).balanceOf(DEAD);
        uint256 lpMinted;
        processingTax = true;
        _approve(address(this), address(router), tokens);
        (tokensUsed, bnbUsed, lpMinted) = router.addLiquidityETH{value: bnb}(address(this), tokens, minTokens, minBNB, DEAD, deadline);
        _approve(address(this), address(router), 0);
        processingTax = false;
        if (tokensUsed < minTokens || tokensUsed > tokens || bnbUsed < minBNB || bnbUsed > bnb
            || lpMinted == 0 || IERC20(pair).balanceOf(DEAD) - lpBefore < lpMinted) {
            revert InvalidSettlement();
        }
    }

    function addPendingLiquidity(uint256 tokens, uint256 bnb, uint256 minTokens, uint256 minBNB, uint256 deadline)
        external nonReentrant
    {
        _authorizeSettlement();
        if (pair == address(0) || tokens == 0 || tokens > pendingLiquidityTokens || bnb == 0 || bnb > pendingLiquidityBNB
            || deadline < block.timestamp) revert InvalidSettlement();
        (uint256 tokensUsed, uint256 bnbUsed) = _addTaxLiquidity(tokens, bnb, minTokens, minBNB, deadline);
        pendingLiquidityTokens -= tokensUsed;
        pendingLiquidityBNB -= bnbUsed;
    }

    function withdrawTaxBNB(address payable recipient) external nonReentrant {
        uint256 amount = claimableBNB[msg.sender];
        if (amount == 0 || recipient == address(0) || recipient == address(this)) revert InvalidSettlement();
        claimableBNB[msg.sender] = 0;
        (bool sent,) = recipient.call{value: amount}("");
        if (!sent) revert PaymentFailed();
        emit TaxBNBWithdrawn(msg.sender, recipient, amount);
    }

    receive() external payable {
        if (msg.sender != address(router)) revert PaymentFailed();
    }
}
