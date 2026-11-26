// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

interface IRewardCampaign {
    function pair() external view returns (address);
    function token() external view returns (address);
}

interface IRewardTaxToken {
    function claimableBNB(address receiver) external view returns (uint256);
    function withdrawTaxBNB(address payable receiver) external;
}

/// @notice Streams already-funded BNB to stakers of the campaign's specific V2 LP.
contract SubscriptionRewards is ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 private constant PRECISION = 1e36;
    address private immutable factory;
    uint32 public immutable duration;
    IRewardCampaign public campaign;
    uint256 public totalStaked;
    uint256 public totalFunded;
    uint256 public totalPaid;
    uint256 public lastUpdate;

    struct Schedule {
        uint256 reserve;
        uint256 secondsLeft;
        uint256 queued;
        uint256 rewardPerLP;
    }
    Schedule private schedule;
    mapping(address => uint256) public staked;
    mapping(address => uint256) private userRewardPerLP;
    mapping(address => uint256) private accrued;

    error InvalidRewardOperation();
    event RewardsFunded(uint256 amount);
    event Staked(address indexed wallet, uint256 amount);
    event Withdrawn(address indexed wallet, uint256 amount);
    event RewardPaid(address indexed wallet, uint256 amount);

    constructor(uint32 duration_) {
        if (duration_ < 1 days || duration_ > 30 days) revert InvalidRewardOperation();
        factory = msg.sender;
        duration = duration_;
    }

    function bind(IRewardCampaign sale) external {
        // The standalone presale can bind its vault during its constructor.
        if (msg.sender != factory || address(campaign) != address(0) || address(sale) == address(0)
            || (address(sale) != factory && address(sale).code.length == 0)) revert InvalidRewardOperation();
        campaign = sale;
    }

    function pair() public view returns (address) {
        return address(campaign) == address(0) ? address(0) : campaign.pair();
    }

    function rewardState() external view returns (uint256 streaming, uint256 queued, uint256 secondsLeft) {
        Schedule memory current = _preview();
        return (current.reserve, current.queued, current.secondsLeft);
    }

    function earned(address account) public view returns (uint256) {
        return accrued[account] + Math.mulDiv(staked[account], _preview().rewardPerLP - userRewardPerLP[account], PRECISION);
    }

    function _preview() private view returns (Schedule memory current) {
        current = schedule;
        if (totalStaked == 0) return current;
        uint256 elapsed = block.timestamp - lastUpdate;
        (uint256 released, uint256 remaining) = _release(current, elapsed);
        if (current.secondsLeft == 0 && current.queued != 0) {
            current.reserve = current.queued;
            current.queued = 0;
            current.secondsLeft = duration;
            (uint256 next,) = _release(current, remaining);
            released += next;
        }
        current.rewardPerLP += Math.mulDiv(released, PRECISION, totalStaked);
    }

    function _release(Schedule memory current, uint256 elapsed) private pure returns (uint256 released, uint256 remaining) {
        if (current.secondsLeft == 0) return (0, elapsed);
        uint256 used = Math.min(elapsed, current.secondsLeft);
        released = Math.mulDiv(current.reserve, used, current.secondsLeft);
        current.reserve -= released;
        current.secondsLeft -= used;
        return (released, elapsed - used);
    }

    function _checkpoint(address account) private {
        schedule = _preview();
        lastUpdate = block.timestamp;
        if (account != address(0)) {
            accrued[account] += Math.mulDiv(staked[account], schedule.rewardPerLP - userRewardPerLP[account], PRECISION);
            userRewardPerLP[account] = schedule.rewardPerLP;
        }
    }

    function syncRewards() external nonReentrant {
        if (pair() == address(0)) revert InvalidRewardOperation();
        IRewardTaxToken token = IRewardTaxToken(campaign.token());
        uint256 amount = token.claimableBNB(address(this));
        if (amount == 0) revert InvalidRewardOperation();
        _checkpoint(address(0));
        uint256 startingBalance = address(this).balance;
        token.withdrawTaxBNB(payable(address(this)));
        if (address(this).balance - startingBalance != amount) revert InvalidRewardOperation();
        schedule.queued += amount;
        if (schedule.secondsLeft == 0) {
            schedule.reserve = schedule.queued;
            schedule.queued = 0;
            schedule.secondsLeft = duration;
        }
        totalFunded += amount;
        emit RewardsFunded(amount);
    }

    function stake(uint256 amount) external nonReentrant {
        address lp = pair();
        if (lp == address(0) || amount == 0) revert InvalidRewardOperation();
        _checkpoint(msg.sender);
        totalStaked += amount;
        staked[msg.sender] += amount;
        IERC20(lp).safeTransferFrom(msg.sender, address(this), amount);
        emit Staked(msg.sender, amount);
    }

    function withdraw(uint256 amount) external nonReentrant {
        if (amount == 0 || amount > staked[msg.sender]) revert InvalidRewardOperation();
        _checkpoint(msg.sender);
        totalStaked -= amount;
        staked[msg.sender] -= amount;
        IERC20(pair()).safeTransfer(msg.sender, amount);
        emit Withdrawn(msg.sender, amount);
    }

    function claim() external nonReentrant {
        _checkpoint(msg.sender);
        uint256 amount = accrued[msg.sender];
        if (amount == 0) revert InvalidRewardOperation();
        accrued[msg.sender] = 0;
        totalPaid += amount;
        (bool sent,) = payable(msg.sender).call{value: amount}("");
        if (!sent) revert InvalidRewardOperation();
        emit RewardPaid(msg.sender, amount);
    }

    receive() external payable {
        if (address(campaign) == address(0) || msg.sender != campaign.token()) revert InvalidRewardOperation();
    }
}
