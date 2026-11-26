// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IERC20, SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {SubscriptionToken} from "./SubscriptionToken.sol";
import {IRewardCampaign} from "./SubscriptionRewards.sol";
import {IV2Pair} from "../Interfaces.sol";

interface IPricePair is IV2Pair {
    function price0CumulativeLast() external view returns (uint256);
    function price1CumulativeLast() external view returns (uint256);
}

/// @notice Each funded batch vests immediately. LP-seconds since the previous
/// distribution prevent a last-block deposit from capturing earlier fees.
contract AutomaticLPRewards is ReentrancyGuard {
    using SafeERC20 for IERC20;
    uint256 private constant SCALE = 1e36;
    uint256 private constant Q112 = 1 << 112;
    uint256 private constant MIN_OBSERVATION = 5 minutes;
    uint256 private constant MAX_OBSERVATION = 1 hours;
    address private immutable factory = msg.sender;
    IRewardCampaign public campaign;
    uint256 public totalStaked;
    uint256 public totalFunded;
    uint256 public totalPaid;
    uint256 public unallocated;
    uint256 private weight;
    uint256 private updated;
    uint256 private cumulativePrice;
    uint256 public observedAt;
    uint256 private average;
    uint256 private averageAt;

    struct Batch { uint256 end; uint256 perWeight; uint256 index; }
    struct Position { uint256 batch; uint256 updated; uint256 weight; uint256 credit; }
    Batch[] private batches;
    mapping(address=>Position) private positions;
    mapping(address=>uint256) public staked;
    event RewardsFunded(uint256 amount);
    event Staked(address indexed wallet,uint256 amount);
    event Withdrawn(address indexed wallet,uint256 amount);
    event RewardPaid(address indexed wallet,uint256 amount);
    error InvalidOperation();

    function bind(IRewardCampaign sale) external {
        if(msg.sender!=factory || address(campaign)!=address(0) || address(sale).code.length==0) revert InvalidOperation();
        campaign=sale;
        batches.push(Batch(block.timestamp,0,0));
        updated=block.timestamp;
    }
    function pair() public view returns(address){return campaign.pair();}
    function _position(address account) private view returns(Position memory p){
        p=positions[account];
        uint256 last=batches.length-1;
        uint256 lp=staked[account];
        if(p.updated==0) return Position(last,block.timestamp,0,0);
        if(p.batch!=last){
            Batch storage first=batches[p.batch+1];
            uint256 firstWeight=p.weight+lp*(first.end-p.updated);
            p.credit+=Math.mulDiv(firstWeight,first.perWeight,SCALE);
            p.credit+=Math.mulDiv(lp,batches[last].index-first.index,SCALE);
            p.weight=0;
            p.updated=batches[last].end;
            p.batch=last;
        }
        p.weight+=lp*(block.timestamp-p.updated);
        p.updated=block.timestamp;
    }
    function earned(address account) external view returns(uint256){return _position(account).credit;}
    function _checkpoint(address account) private {
        weight+=totalStaked*(block.timestamp-updated);
        updated=block.timestamp;
        positions[account]=_position(account);
    }
    function stake(uint256 amount) external nonReentrant {
        address lp=pair();
        if(lp==address(0)||amount==0||SubscriptionToken(payable(campaign.token())).settlementTax().miningShare==0)
            revert InvalidOperation();
        _checkpoint(msg.sender);
        staked[msg.sender]+=amount;
        totalStaked+=amount;
        IERC20(lp).safeTransferFrom(msg.sender,address(this),amount);
        emit Staked(msg.sender,amount);
    }
    function withdraw(uint256 amount) external nonReentrant {
        if(amount==0||amount>staked[msg.sender]) revert InvalidOperation();
        _checkpoint(msg.sender);
        staked[msg.sender]-=amount;
        totalStaked-=amount;
        IERC20(pair()).safeTransfer(msg.sender,amount);
        emit Withdrawn(msg.sender,amount);
    }
    function claim() external nonReentrant {
        Position memory p=_position(msg.sender);
        uint256 amount=p.credit;
        if(amount==0) revert InvalidOperation();
        p.credit=0;
        positions[msg.sender]=p;
        totalPaid+=amount;
        (bool sent,)=msg.sender.call{value:amount}("");
        if(!sent) revert InvalidOperation();
        emit RewardPaid(msg.sender,amount);
    }
    function _reserves() private view returns(uint256 rt,uint256 rb,uint256 current){
        IPricePair lp=IPricePair(pair());
        (uint112 a,uint112 b,uint32 time)=lp.getReserves();
        bool first=lp.token0()==campaign.token();
        (rt,rb)=first?(a,b):(b,a);
        if(rt==0||rb==0) revert InvalidOperation();
        unchecked{
            uint32 elapsed=uint32(block.timestamp)-time;
            current=(first?lp.price0CumulativeLast():lp.price1CumulativeLast())+(rb*Q112/rt)*elapsed;
        }
    }
    function observe() external {
        if(block.timestamp<observedAt+MIN_OBSERVATION) revert InvalidOperation();
        (,,uint256 current)=_reserves();
        uint256 elapsed=block.timestamp-observedAt;
        if(observedAt!=0 && elapsed<=MAX_OBSERVATION){
            unchecked {average=(current-cumulativePrice)/elapsed;}
            averageAt=block.timestamp;
        }
        observedAt=block.timestamp;
        cumulativePrice=current;
    }

    /// @dev At most 0.25% of pool reserves per swap. Reject stale prices and
    /// deviations above 3% from the independent V2 cumulative observation.
    function quoteBatch() public view returns(uint256 amount,uint256 floorBNB,uint256 minTokens,uint256 minBNB){
        if(average==0||block.timestamp>averageAt+MAX_OBSERVATION) return (0,0,0,0);
        (uint256 rt,uint256 rb,)=_reserves();
        uint256 spot=rb*Q112/rt;
        if(spot<average*97/100||spot>average*103/100) return (0,0,0,0);
        SubscriptionToken token=SubscriptionToken(payable(campaign.token()));
        uint256 parked=token.pendingLiquidityTokens();
        amount=Math.min(token.balanceOf(address(token))-parked,rt/400);
        SubscriptionToken.TaxConfig memory config=token.settlementTax();
        uint256 forLP=amount*config.liquidityShare/20000;
        uint256 swapIn=amount-forLP-amount*config.burnShare/10000;
        if(swapIn==0)return (0,0,0,0);
        uint256 out=swapIn*9975*rb/(rt*10000+swapIn*9975);
        floorBNB=Math.max(out*99/100,Math.mulDiv(swapIn,average,Q112)*96/100);
        if(floorBNB==0||out<floorBNB)return (0,0,0,0);
        uint256 bnbLP=out*forLP/swapIn;
        if(bnbLP!=0){
            uint256 available=forLP+parked;
            uint256 nativeAmount=bnbLP+token.pendingLiquidityBNB();
            minTokens=Math.min(available,nativeAmount*(rt+swapIn)/(rb-out))*99/100;
            minBNB=Math.min(nativeAmount,available*(rb-out)/(rt+swapIn))*99/100;
            if(minTokens==0||minBNB==0)return (0,0,0,0);
        }
    }

    function harvest() external nonReentrant {
        SubscriptionToken token=SubscriptionToken(payable(campaign.token()));
        (uint256 amount,uint256 floorBNB,uint256 minTokens,uint256 minBNB)=quoteBatch();
        if(amount!=0) token.settleTax(amount,floorBNB,minTokens,minBNB,block.timestamp);
        uint256 incoming=token.claimableBNB(address(this));
        if(incoming!=0){
            token.withdrawTaxBNB(payable(address(this)));
            totalFunded+=incoming;
            unallocated+=incoming;
            emit RewardsFunded(incoming);
        }
        uint256 elapsedWeight=weight+totalStaked*(block.timestamp-updated);
        if(elapsedWeight==0||unallocated==0){
            if(amount==0&&incoming==0) revert InvalidOperation();
            return;
        }
        uint256 rate=Math.mulDiv(unallocated,SCALE,elapsedWeight);
        if(rate==0)return;
        Batch storage previous=batches[batches.length-1];
        batches.push(Batch(block.timestamp,rate,previous.index+rate*(block.timestamp-previous.end)));
        // Keep sub-wei rounding dust solvent. Each credited round rounds down.
        unallocated=0;
        weight=0;
        updated=block.timestamp;
    }
    receive() external payable {if(msg.sender!=campaign.token()) revert InvalidOperation();}
}
