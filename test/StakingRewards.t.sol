// SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {Test} from "forge-std/Test.sol";
import {StakingRewards} from "../src/StakingRewards.sol";
import {IStakingRewards} from "../src/IStakingRewards.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

import {MockERC20} from "./mocks/MockERC20.sol";

contract StakingRewardsTest is Test {
    StakingRewards public stakingRewards;

    MockERC20 public stakingToken;
    MockERC20 public rewardsToken;

    address public owner;
    address public user;

    uint256 public constant INITIAL_TOKEN_BALANCE = 1_000_000 ether;

    function setUp() public {
        owner = makeAddr("owner");
        user = makeAddr("user");

        stakingToken = new MockERC20("Staking Token", "STK");
        rewardsToken = new MockERC20("Reward Token", "RWD");

        stakingRewards = new StakingRewards(
            owner,
            address(stakingToken),
            address(rewardsToken)
        );
        stakingToken.mint(user, INITIAL_TOKEN_BALANCE);
    }
    function testDeployment() public view {
        assertEq(address(stakingRewards.stakingToken()), address(stakingToken));

        assertEq(address(stakingRewards.rewardsToken()), address(rewardsToken));

        assertEq(stakingRewards.owner(), owner);

        assertEq(stakingRewards.REWARDS_DURATION(), 300 days);

        assertEq(stakingRewards.totalSupply(), 0);
    }
    function testRevertWhenOwnerIsZeroAddress() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                Ownable.OwnableInvalidOwner.selector,
                address(0)
            )
        );

        new StakingRewards(
            address(0),
            address(stakingToken),
            address(rewardsToken)
        );
    }

    function testRevertWhenStakingTokenIsZeroAddress() public {
        vm.expectRevert(IStakingRewards.ZeroAddress.selector);

        new StakingRewards(owner, address(0), address(rewardsToken));
    }

    function testRevertWhenRewardsTokenIsZeroAddress() public {
        vm.expectRevert(IStakingRewards.ZeroAddress.selector);

        new StakingRewards(owner, address(stakingToken), address(0));
    }
    function testStake() public {
        uint256 amount = 100 ether;

        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), amount);
        stakingRewards.stake(amount);

        vm.stopPrank();

        assertEq(stakingRewards.totalSupply(), amount);
        assertEq(stakingRewards.balanceOf(user), amount);

        assertEq(stakingToken.balanceOf(user), INITIAL_TOKEN_BALANCE - amount);

        assertEq(stakingToken.balanceOf(address(stakingRewards)), amount);
    }
    function testRevertWhenStakeAmountIsZero() public {
        vm.startPrank(user);

        vm.expectRevert(IStakingRewards.ZeroAmount.selector);

        stakingRewards.stake(0);

        vm.stopPrank();
    }
    function testRevertWhenStakeExceedsAllowance() public {
        uint256 amount = 100 ether;

        vm.startPrank(user);

        // Allow only 50 tokens, but try to stake 100.
        stakingToken.approve(address(stakingRewards), 50 ether);

        vm.expectRevert();

        stakingRewards.stake(amount);

        vm.stopPrank();
    }
    function testRevertWhenStakeExceedsBalance() public {
        uint256 amount = INITIAL_TOKEN_BALANCE + 1 ether;

        vm.startPrank(user);

        // Allow enough tokens.
        stakingToken.approve(address(stakingRewards), amount);

        vm.expectRevert();

        stakingRewards.stake(amount);

        vm.stopPrank();
    }
    function testWithdraw() public {
        uint256 stakeAmount = 100 ether;
        uint256 withdrawAmount = 40 ether;

        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);

        stakingRewards.withdraw(withdrawAmount);

        vm.stopPrank();

        assertEq(stakingRewards.totalSupply(), stakeAmount - withdrawAmount);

        assertEq(stakingRewards.balanceOf(user), stakeAmount - withdrawAmount);

        assertEq(
            stakingToken.balanceOf(user),
            INITIAL_TOKEN_BALANCE - stakeAmount + withdrawAmount
        );

        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            stakeAmount - withdrawAmount
        );
    }
    function testRevertWhenWithdrawAmountIsZero() public {
        vm.startPrank(user);

        vm.expectRevert(IStakingRewards.ZeroAmount.selector);

        stakingRewards.withdraw(0);

        vm.stopPrank();
    }
    function testRevertWhenWithdrawExceedsStakeBalance() public {
        uint256 stakeAmount = 100 ether;
        uint256 withdrawAmount = 101 ether;

        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);

        vm.expectRevert(IStakingRewards.InsufficientStakeBalance.selector);

        stakingRewards.withdraw(withdrawAmount);

        vm.stopPrank();
    }
    function testNotifyRewardAmount() public {
        uint256 reward = 300 ether;

        // Fund the reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        assertEq(
            stakingRewards.rewardRate(),
            reward / stakingRewards.REWARDS_DURATION()
        );

        assertEq(
            stakingRewards.periodFinish(),
            block.timestamp + stakingRewards.REWARDS_DURATION()
        );

        assertEq(stakingRewards.lastUpdateTime(), block.timestamp);
    }
    function testEarnedAfterTime() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        // Give the user staking tokens.
        stakingToken.mint(user, stakeAmount);

        // Fund the reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes 100 STK.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Owner starts the reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        // Move forward by 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 earned = stakingRewards.earned(user);

        // 300 RWD over 300 days = 30 RWD after 30 days.
        uint256 expectedRewardRate = reward / stakingRewards.REWARDS_DURATION();

        uint256 expectedEarned = expectedRewardRate * 30 days;

        assertEq(earned, expectedEarned);
    }
    function testRewardsAreDistributedProportionally() public {
        uint256 user1Stake = 25 ether;
        uint256 user2Stake = 75 ether;
        uint256 reward = 300 ether;

        stakingToken.mint(user, user1Stake);

        address user2 = makeAddr("user2");
        stakingToken.mint(user2, user2Stake);

        rewardsToken.mint(address(stakingRewards), reward);

        // User 1 stakes 25 STK.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), user1Stake);
        stakingRewards.stake(user1Stake);
        vm.stopPrank();

        // User 2 stakes 75 STK.
        vm.startPrank(user2);
        stakingToken.approve(address(stakingRewards), user2Stake);
        stakingRewards.stake(user2Stake);
        vm.stopPrank();

        // Owner starts the reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        // Move forward by 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 earnedUser1 = stakingRewards.earned(user);
        uint256 earnedUser2 = stakingRewards.earned(user2);

        uint256 expectedRewardRate = reward / stakingRewards.REWARDS_DURATION();

        uint256 totalReward = expectedRewardRate * 30 days;

        uint256 expectedUser1 = (totalReward * user1Stake) /
            (user1Stake + user2Stake);

        uint256 expectedUser2 = (totalReward * user2Stake) /
            (user1Stake + user2Stake);

        assertEq(earnedUser1, expectedUser1);
        assertEq(earnedUser2, expectedUser2);
    }
    function testNewStakerDoesNotReceivePreviousRewards() public {
        uint256 firstStake = 100 ether;
        uint256 secondStake = 100 ether;
        uint256 reward = 300 ether;

        address user2 = makeAddr("user2");

        stakingToken.mint(user, firstStake);
        stakingToken.mint(user2, secondStake);

        rewardsToken.mint(address(stakingRewards), reward);

        // User 1 stakes before the reward period starts.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), firstStake);
        stakingRewards.stake(firstStake);
        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        // 30 days pass with only User 1 staking.
        vm.warp(block.timestamp + 30 days);

        uint256 user1EarnedBeforeSecondStake = stakingRewards.earned(user);

        // User 2 enters the staking pool.
        vm.startPrank(user2);
        stakingToken.approve(address(stakingRewards), secondStake);
        stakingRewards.stake(secondStake);
        vm.stopPrank();

        // Another 30 days pass with two users staking equally.
        vm.warp(block.timestamp + 30 days);

        uint256 user1Earned = stakingRewards.earned(user);

        uint256 user2Earned = stakingRewards.earned(user2);

        // During the first 30 days User 1 had 100% of the stake.
        // During the second 30 days both users had 50% each.
        //
        // Therefore:
        //
        // User 1:
        // 30 RWD from the first 30 days
        // + 15 RWD from the second 30 days
        // = 45 RWD
        //
        // User 2:
        // 15 RWD from the second 30 days
        // = 15 RWD

        uint256 expectedRewardRate = reward / stakingRewards.REWARDS_DURATION();

        uint256 rewardFor30Days = expectedRewardRate * 30 days;

        uint256 expectedUser1 = rewardFor30Days + (rewardFor30Days / 2);

        uint256 expectedUser2 = rewardFor30Days / 2;

        assertEq(user1EarnedBeforeSecondStake, rewardFor30Days);

        assertEq(user1Earned, expectedUser1);
        assertEq(user2Earned, expectedUser2);
    }
    function testWithdrawDoesNotLoseAccruedRewards() public {
        uint256 user1Stake = 100 ether;
        uint256 user2Stake = 100 ether;
        uint256 reward = 300 ether;

        address user2 = makeAddr("user2");

        stakingToken.mint(user, user1Stake);
        stakingToken.mint(user2, user2Stake);

        rewardsToken.mint(address(stakingRewards), reward);

        // User 1 stakes 100.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), user1Stake);
        stakingRewards.stake(user1Stake);
        vm.stopPrank();

        // User 2 stakes 100.
        vm.startPrank(user2);
        stakingToken.approve(address(stakingRewards), user2Stake);
        stakingRewards.stake(user2Stake);
        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        // First 30 days: both users have 50% each.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedRewardRate = reward / stakingRewards.REWARDS_DURATION();

        uint256 rewardFor30Days = expectedRewardRate * 30 days;

        uint256 expectedUser1BeforeWithdraw = rewardFor30Days / 2;

        assertEq(stakingRewards.earned(user), expectedUser1BeforeWithdraw);

        // User 1 withdraws his entire stake.
        vm.prank(user);
        stakingRewards.withdraw(user1Stake);

        // User 1 should keep the rewards already earned.
        assertEq(stakingRewards.rewards(user), expectedUser1BeforeWithdraw);

        assertEq(stakingRewards.balanceOf(user), 0);

        assertEq(stakingRewards.totalSupply(), user2Stake);

        // Another 30 days pass.
        vm.warp(block.timestamp + 30 days);

        // User 1 is no longer staking, so he receives no additional rewards.
        assertEq(stakingRewards.earned(user), expectedUser1BeforeWithdraw);

        // User 2 now receives 100% of the new rewards.
        uint256 expectedUser2 = rewardFor30Days / 2 + rewardFor30Days;

        assertEq(stakingRewards.earned(user2), expectedUser2);
    }
    function testGetReward() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        stakingToken.mint(user, stakeAmount);
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Owner starts reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        // 30 days pass.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedRewardRate = reward / stakingRewards.REWARDS_DURATION();

        uint256 expectedReward = expectedRewardRate * 30 days;

        uint256 userBalanceBefore = rewardsToken.balanceOf(user);

        // Check the expected event.
        vm.expectEmit(true, false, false, true);
        emit IStakingRewards.RewardPaid(user, expectedReward);

        vm.prank(user);
        stakingRewards.getReward();

        // User received the reward.
        assertEq(
            rewardsToken.balanceOf(user),
            userBalanceBefore + expectedReward
        );

        // Stored reward was cleared.
        assertEq(stakingRewards.rewards(user), 0);
    }
    function testCannotClaimSameRewardTwice() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        stakingToken.mint(user, stakeAmount);
        rewardsToken.mint(address(stakingRewards), reward);

        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        vm.warp(block.timestamp + 30 days);

        uint256 expectedReward = stakingRewards.rewardRate() * 30 days;

        vm.startPrank(user);

        stakingRewards.getReward();

        uint256 balanceAfterFirstClaim = rewardsToken.balanceOf(user);

        // Second claim should not pay anything.
        stakingRewards.getReward();

        uint256 balanceAfterSecondClaim = rewardsToken.balanceOf(user);

        vm.stopPrank();

        assertEq(balanceAfterFirstClaim, expectedReward);

        assertEq(balanceAfterSecondClaim, balanceAfterFirstClaim);

        assertEq(stakingRewards.rewards(user), 0);
    }
    function testNotifyRewardAmountDuringActivePeriod() public {
        uint256 initialReward = 300 ether;
        uint256 additionalReward = 300 ether;

        rewardsToken.mint(
            address(stakingRewards),
            initialReward + additionalReward
        );

        // Start the first 300-day reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(initialReward);

        uint256 initialRewardRate = initialReward /
            stakingRewards.REWARDS_DURATION();

        assertEq(stakingRewards.rewardRate(), initialRewardRate);

        // Advance 100 days.
        vm.warp(block.timestamp + 100 days);

        uint256 remainingTime = stakingRewards.periodFinish() - block.timestamp;

        uint256 leftoverRewards = remainingTime * initialRewardRate;

        // Restart the period with additional rewards.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(additionalReward);

        uint256 expectedRewardRate = (additionalReward + leftoverRewards) /
            stakingRewards.REWARDS_DURATION();

        assertEq(stakingRewards.rewardRate(), expectedRewardRate);

        // The new period must last another 300 days.
        assertEq(
            stakingRewards.periodFinish(),
            block.timestamp + stakingRewards.REWARDS_DURATION()
        );

        assertEq(stakingRewards.lastUpdateTime(), block.timestamp);
    }
    function testNotifyRewardAmountWithZeroReward() public {
        uint256 initialReward = 300 ether;

        rewardsToken.mint(address(stakingRewards), initialReward);

        // Start the initial reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(initialReward);

        uint256 initialRewardRate = stakingRewards.rewardRate();

        // Advance 100 days.
        vm.warp(block.timestamp + 100 days);

        uint256 remainingTime = stakingRewards.periodFinish() - block.timestamp;

        uint256 leftoverRewards = remainingTime * initialRewardRate;

        // Restart the period without adding new rewards.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(0);

        uint256 expectedRewardRate = leftoverRewards /
            stakingRewards.REWARDS_DURATION();

        assertEq(stakingRewards.rewardRate(), expectedRewardRate);

        // A completely new 300-day period has started.
        assertEq(
            stakingRewards.periodFinish(),
            block.timestamp + stakingRewards.REWARDS_DURATION()
        );

        assertEq(stakingRewards.lastUpdateTime(), block.timestamp);
    }
    function testNotifyRewardAmountAfterPeriodEndsWithoutFunding() public {
        uint256 initialReward = 300 ether;

        rewardsToken.mint(address(stakingRewards), initialReward);

        // Start the initial reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(initialReward);

        // Move exactly to the end of the reward period.
        vm.warp(stakingRewards.periodFinish());

        // Restart with no additional rewards.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(0);

        // No rewards remain, therefore rewardRate must be zero.
        assertEq(stakingRewards.rewardRate(), 0);

        // A new 300-day period is technically created,
        // but it distributes zero rewards.
        assertEq(
            stakingRewards.periodFinish(),
            block.timestamp + stakingRewards.REWARDS_DURATION()
        );

        assertEq(stakingRewards.lastUpdateTime(), block.timestamp);
    }
    function testNotifyRewardAmountRevertsWhenRewardBalanceIsInsufficient()
        public
    {
        uint256 requestedReward = 300 ether;
        uint256 availableReward = 100 ether;

        rewardsToken.mint(address(stakingRewards), availableReward);

        // Save the initial state.
        uint256 initialRewardRate = stakingRewards.rewardRate();

        uint256 initialPeriodFinish = stakingRewards.periodFinish();

        uint256 initialLastUpdateTime = stakingRewards.lastUpdateTime();

        uint256 expectedRequiredBalance = requestedReward;

        vm.prank(owner);

        vm.expectRevert(
            abi.encodeWithSelector(
                IStakingRewards.InsufficientRewardBalance.selector,
                availableReward,
                expectedRequiredBalance
            )
        );

        stakingRewards.notifyRewardAmount(requestedReward);

        // State must remain unchanged after revert.
        assertEq(stakingRewards.rewardRate(), initialRewardRate);

        assertEq(stakingRewards.periodFinish(), initialPeriodFinish);

        assertEq(stakingRewards.lastUpdateTime(), initialLastUpdateTime);

        // Reward tokens must remain in the contract.
        assertEq(
            rewardsToken.balanceOf(address(stakingRewards)),
            availableReward
        );
    }
    function testNotifyRewardAmountRevertsDuringActivePeriodWhenBalanceIsInsufficient()
        public
    {
        uint256 initialReward = 300 ether;
        uint256 additionalReward = 300 ether;

        // Fund the contract only with the initial reward.
        rewardsToken.mint(address(stakingRewards), initialReward);

        // Start the first reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(initialReward);

        // Let 100 days pass.
        vm.warp(block.timestamp + 100 days);

        // Save state before the failed transaction.
        uint256 initialRewardRate = stakingRewards.rewardRate();

        uint256 initialPeriodFinish = stakingRewards.periodFinish();

        uint256 initialLastUpdateTime = stakingRewards.lastUpdateTime();

        uint256 initialRewardPerTokenStored = stakingRewards
            .rewardPerTokenStored();

        uint256 remainingTime = initialPeriodFinish - block.timestamp;

        uint256 leftoverRewards = remainingTime * initialRewardRate;

        uint256 expectedRequiredBalance = additionalReward + leftoverRewards;

        uint256 availableBalance = rewardsToken.balanceOf(
            address(stakingRewards)
        );

        vm.prank(owner);

        vm.expectRevert(
            abi.encodeWithSelector(
                IStakingRewards.InsufficientRewardBalance.selector,
                availableBalance,
                expectedRequiredBalance
            )
        );

        stakingRewards.notifyRewardAmount(additionalReward);

        // Everything must remain unchanged after revert.
        assertEq(stakingRewards.rewardRate(), initialRewardRate);

        assertEq(stakingRewards.periodFinish(), initialPeriodFinish);

        assertEq(stakingRewards.lastUpdateTime(), initialLastUpdateTime);

        assertEq(
            stakingRewards.rewardPerTokenStored(),
            initialRewardPerTokenStored
        );

        assertEq(
            rewardsToken.balanceOf(address(stakingRewards)),
            availableBalance
        );
    }
    function testExitWithdrawsStakeAndClaimsReward() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        stakingToken.mint(user, stakeAmount);
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes tokens.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Start the reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        // Let 30 days pass.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedReward = stakingRewards.rewardRate() * 30 days;

        uint256 userStakingBalanceBefore = stakingToken.balanceOf(user);

        uint256 userRewardBalanceBefore = rewardsToken.balanceOf(user);

        // User exits.
        vm.prank(user);
        stakingRewards.exit();

        // All staked tokens must be returned.
        assertEq(
            stakingToken.balanceOf(user),
            userStakingBalanceBefore + stakeAmount
        );

        // User must receive accumulated rewards.
        assertEq(
            rewardsToken.balanceOf(user),
            userRewardBalanceBefore + expectedReward
        );

        // User must no longer have a stake.
        assertEq(stakingRewards.balanceOf(user), 0);

        // No stake remains in the pool.
        assertEq(stakingRewards.totalSupply(), 0);

        // Claimed rewards must be cleared.
        assertEq(stakingRewards.rewards(user), 0);
    }
    function testNotifyRewardAmountRevertsWhenCallerIsNotOwner() public {
        uint256 reward = 300 ether;

        // Fund the contract so that failure happens specifically
        // because of access control, not insufficient balance.
        rewardsToken.mint(address(stakingRewards), reward);

        vm.expectRevert(
            abi.encodeWithSelector(
                Ownable.OwnableUnauthorizedAccount.selector,
                user
            )
        );

        vm.prank(user);
        stakingRewards.notifyRewardAmount(reward);

        // State must remain unchanged.
        assertEq(stakingRewards.rewardRate(), 0);

        assertEq(stakingRewards.periodFinish(), 0);
    }
    function testWithdrawZeroAmountReverts() public {
        vm.prank(user);

        vm.expectRevert(IStakingRewards.ZeroAmount.selector);

        stakingRewards.withdraw(0);
    }
    function testWithdrawMoreThanStakedRevertsAndStateIsUnchanged() public {
        uint256 stakeAmount = 100 ether;
        uint256 withdrawAmount = 150 ether;

        stakingToken.mint(user, stakeAmount);

        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Save state before the failed withdrawal.
        uint256 userStakeBefore = stakingRewards.balanceOf(user);

        uint256 totalSupplyBefore = stakingRewards.totalSupply();

        uint256 userTokenBalanceBefore = stakingToken.balanceOf(user);

        uint256 contractTokenBalanceBefore = stakingToken.balanceOf(
            address(stakingRewards)
        );

        vm.prank(user);

        vm.expectRevert(IStakingRewards.InsufficientStakeBalance.selector);

        stakingRewards.withdraw(withdrawAmount);

        // User's recorded stake must remain unchanged.
        assertEq(stakingRewards.balanceOf(user), userStakeBefore);

        // Total staked supply must remain unchanged.
        assertEq(stakingRewards.totalSupply(), totalSupplyBefore);

        // User must not receive any tokens.
        assertEq(stakingToken.balanceOf(user), userTokenBalanceBefore);

        // Contract must still hold all staked tokens.
        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            contractTokenBalanceBefore
        );
    }
    function testPartialWithdraw() public {
        uint256 stakeAmount = 100 ether;
        uint256 withdrawAmount = 40 ether;

        stakingToken.mint(user, stakeAmount);

        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);

        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        uint256 userTokenBalanceBefore = stakingToken.balanceOf(user);

        uint256 contractTokenBalanceBefore = stakingToken.balanceOf(
            address(stakingRewards)
        );

        vm.prank(user);
        stakingRewards.withdraw(withdrawAmount);

        // User receives withdrawn tokens.
        assertEq(
            stakingToken.balanceOf(user),
            userTokenBalanceBefore + withdrawAmount
        );

        // Contract balance decreases.
        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            contractTokenBalanceBefore - withdrawAmount
        );

        // User still has the remaining stake.
        assertEq(stakingRewards.balanceOf(user), stakeAmount - withdrawAmount);

        // Total supply is updated correctly.
        assertEq(stakingRewards.totalSupply(), stakeAmount - withdrawAmount);
    }
    function testRewardsArePreservedWhenUserStakesAgain() public {
        uint256 firstStake = 100 ether;
        uint256 secondStake = 100 ether;
        uint256 reward = 300 ether;

        // Give the user staking tokens.
        stakingToken.mint(user, firstStake + secondStake);

        // Fund the reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // First stake: 100 STK.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), firstStake + secondStake);

        stakingRewards.stake(firstStake);

        vm.stopPrank();

        // Start the reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        // 30 days with 100 STK staked.
        vm.warp(block.timestamp + 30 days);

        uint256 rewardRate = stakingRewards.rewardRate();

        uint256 expectedFirstPeriodReward = rewardRate * 30 days;

        // User stakes another 100 STK.
        vm.prank(user);
        stakingRewards.stake(secondStake);

        // Rewards earned before the second stake
        // must be preserved.
        assertApproxEqAbs(
            stakingRewards.rewards(user),
            expectedFirstPeriodReward,
            1
        );

        // User's total stake must now be 200 STK.
        assertEq(stakingRewards.balanceOf(user), firstStake + secondStake);

        assertEq(stakingRewards.totalSupply(), firstStake + secondStake);
    }
    function testSecondUserStakingLaterDoesNotReceivePastRewards() public {
        address user2 = makeAddr("user2");

        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        // Give both users staking tokens.
        stakingToken.mint(user, stakeAmount);
        stakingToken.mint(user2, stakeAmount);

        // Fund the reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // User 1 stakes first.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // First user is the only staker for 30 days.
        vm.warp(block.timestamp + 30 days);

        // User 2 joins after 30 days.
        vm.startPrank(user2);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Both users stake for the next 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 firstPeriodReward = rewardRate * 30 days;

        uint256 secondPeriodReward = rewardRate * 30 days;

        // User 1 receives:
        // 100% during the first 30 days
        // + 50% during the next 30 days.
        uint256 expectedUser1Reward = firstPeriodReward +
            secondPeriodReward /
            2;

        // User 2 receives:
        // 0 during the first 30 days
        // + 50% during the next 30 days.
        uint256 expectedUser2Reward = secondPeriodReward / 2;

        assertApproxEqAbs(stakingRewards.earned(user), expectedUser1Reward, 2);

        assertApproxEqAbs(stakingRewards.earned(user2), expectedUser2Reward, 2);
    }
    function testPartialWithdrawUpdatesFutureRewardDistribution() public {
        address user2 = makeAddr("user2");

        uint256 initialStake = 100 ether;
        uint256 withdrawAmount = 50 ether;
        uint256 reward = 300 ether;

        // Fund both users.
        stakingToken.mint(user, initialStake);
        stakingToken.mint(user2, initialStake);

        // Fund reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // Both users stake 100 STK.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), initialStake);
        stakingRewards.stake(initialStake);
        vm.stopPrank();

        vm.startPrank(user2);
        stakingToken.approve(address(stakingRewards), initialStake);
        stakingRewards.stake(initialStake);
        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // Both users stake equally for 30 days.
        vm.warp(block.timestamp + 30 days);

        // User 1 withdraws 50 STK.
        vm.prank(user);
        stakingRewards.withdraw(withdrawAmount);

        // Now:
        // User 1 = 50 STK
        // User 2 = 100 STK
        vm.warp(block.timestamp + 30 days);

        uint256 firstPeriodReward = rewardRate * 30 days;

        uint256 secondPeriodReward = rewardRate * 30 days;

        // First 30 days:
        // Both receive 50%.
        uint256 firstPeriodShare = firstPeriodReward / 2;

        // Next 30 days:
        // User 1 has 50 / 150 = 1/3.
        // User 2 has 100 / 150 = 2/3.
        uint256 expectedUser1Reward = firstPeriodShare + secondPeriodReward / 3;

        uint256 expectedUser2Reward = firstPeriodShare +
            (secondPeriodReward * 2) /
            3;

        assertApproxEqAbs(stakingRewards.earned(user), expectedUser1Reward, 2);

        assertApproxEqAbs(stakingRewards.earned(user2), expectedUser2Reward, 2);

        // Verify final stake balances.
        assertEq(stakingRewards.balanceOf(user), initialStake - withdrawAmount);

        assertEq(stakingRewards.balanceOf(user2), initialStake);

        assertEq(stakingRewards.totalSupply(), 150 ether);
    }
    function testNoRewardsAccrueWhenTotalSupplyIsZero() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        // Give the user staking tokens.
        stakingToken.mint(user, stakeAmount);

        // Fund the reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Start the reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        // Let rewards accrue for 30 days.
        vm.warp(block.timestamp + 30 days);

        // User withdraws all stake.
        vm.prank(user);
        stakingRewards.withdraw(stakeAmount);

        // Rewards accrued before withdrawal are preserved.
        uint256 rewardBeforeEmptyPeriod = stakingRewards.rewards(user);

        uint256 rewardPerTokenBeforeEmptyPeriod = stakingRewards
            .rewardPerTokenStored();

        // Pool is now empty.
        assertEq(stakingRewards.totalSupply(), 0);

        // Let another 30 days pass with no stakers.
        vm.warp(block.timestamp + 30 days);

        // rewardPerToken must not increase while totalSupply == 0.
        assertEq(
            stakingRewards.rewardPerToken(),
            rewardPerTokenBeforeEmptyPeriod
        );

        // User's already earned reward must not change.
        assertEq(stakingRewards.earned(user), rewardBeforeEmptyPeriod);
    }
    function testNewStakerDoesNotReceiveRewardsForEmptyPoolPeriod() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        stakingToken.mint(user, stakeAmount);
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes and starts the reward period.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // User earns rewards for 30 days.
        vm.warp(block.timestamp + 30 days);

        // User withdraws everything. Pool becomes empty.
        vm.prank(user);
        stakingRewards.withdraw(stakeAmount);

        uint256 rewardBeforeEmptyPeriod = stakingRewards.rewards(user);

        assertEq(stakingRewards.totalSupply(), 0);

        // Pool remains empty for 30 days.
        vm.warp(block.timestamp + 30 days);

        // New user enters.
        address user2 = makeAddr("user2");

        stakingToken.mint(user2, stakeAmount);

        vm.startPrank(user2);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // User 2 must start with zero rewards.
        assertEq(stakingRewards.earned(user2), 0);

        // The first user's rewards must not increase.
        assertEq(stakingRewards.earned(user), rewardBeforeEmptyPeriod);

        // Let user2 stake for another 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedUser2Reward = rewardRate * 30 days;

        assertApproxEqAbs(stakingRewards.earned(user2), expectedUser2Reward, 2);

        // User1 still has only the rewards earned
        // before leaving the pool.
        assertEq(stakingRewards.earned(user), rewardBeforeEmptyPeriod);
    }
    function testRewardsStopAccruingAfterPeriodFinish() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        // Give the user staking tokens.
        stakingToken.mint(user, stakeAmount);

        // Fund the reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);

        stakingRewards.stake(stakeAmount);

        vm.stopPrank();

        // Start the reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        uint256 periodFinish = stakingRewards.periodFinish();

        // Move exactly to the end of the reward period.
        vm.warp(periodFinish);

        uint256 earnedAtPeriodFinish = stakingRewards.earned(user);

        uint256 expectedReward = rewardRate * stakingRewards.REWARDS_DURATION();

        assertEq(earnedAtPeriodFinish, expectedReward);

        // Move another 30 days after the period has finished.
        vm.warp(periodFinish + 30 days);

        // Rewards must not increase after periodFinish.
        assertEq(stakingRewards.earned(user), earnedAtPeriodFinish);
    }
    function testNotifyRewardAmountStartsNewPeriodAfterPreviousPeriodFinished()
        public
    {
        uint256 stakeAmount = 100 ether;
        uint256 firstReward = 300 ether;
        uint256 secondReward = 600 ether;

        // Give the user staking tokens.
        stakingToken.mint(user, stakeAmount);

        // Fund the first reward period.
        rewardsToken.mint(address(stakingRewards), firstReward);

        // User stakes.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Start the first 300-day period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(firstReward);

        uint256 firstRewardRate = stakingRewards.rewardRate();

        uint256 firstPeriodFinish = stakingRewards.periodFinish();

        // Move to the end of the first period.
        vm.warp(firstPeriodFinish);

        uint256 earnedAfterFirstPeriod = stakingRewards.earned(user);

        assertEq(
            earnedAfterFirstPeriod,
            firstRewardRate * stakingRewards.REWARDS_DURATION()
        );

        // Add rewards for the second period.
        rewardsToken.mint(address(stakingRewards), secondReward);

        // Start a new reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(secondReward);

        uint256 secondPeriodFinish = stakingRewards.periodFinish();

        // The new period must be exactly 300 days.
        assertEq(
            secondPeriodFinish,
            block.timestamp + stakingRewards.REWARDS_DURATION()
        );

        // New reward rate must be based on the second reward amount.
        assertEq(
            stakingRewards.rewardRate(),
            secondReward / stakingRewards.REWARDS_DURATION()
        );

        // Let 30 days of the new period pass.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedNewPeriodReward = stakingRewards.rewardRate() * 30 days;

        // Total earned rewards =
        // first period + rewards from the new period.
        assertEq(
            stakingRewards.earned(user),
            earnedAfterFirstPeriod + expectedNewPeriodReward
        );
    }
    function testNotifyRewardAmountIncludesLeftoverRewards() public {
        uint256 stakeAmount = 100 ether;
        uint256 firstReward = 300 ether;
        uint256 additionalReward = 300 ether;

        // Give the user staking tokens.
        stakingToken.mint(user, stakeAmount);

        // Fund the first reward period.
        rewardsToken.mint(address(stakingRewards), firstReward);

        // User stakes.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Start the first period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(firstReward);

        uint256 oldRewardRate = stakingRewards.rewardRate();

        // Let 100 days pass.
        vm.warp(block.timestamp + 100 days);

        // Calculate remaining rewards before restart.
        uint256 remainingTime = stakingRewards.periodFinish() - block.timestamp;

        uint256 leftoverRewards = remainingTime * oldRewardRate;

        // Add additional rewards.
        rewardsToken.mint(address(stakingRewards), additionalReward);

        // Expected new reward rate.
        uint256 expectedNewRewardRate = (additionalReward + leftoverRewards) /
            stakingRewards.REWARDS_DURATION();

        // Restart before the old period finishes.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(additionalReward);

        // Check the new reward rate.
        assertEq(stakingRewards.rewardRate(), expectedNewRewardRate);

        // Check the new 300-day period.
        assertEq(
            stakingRewards.periodFinish(),
            block.timestamp + stakingRewards.REWARDS_DURATION()
        );

        // Rewards earned during the first 100 days
        // must be preserved.
        uint256 expectedFirstPeriodReward = oldRewardRate * 100 days;

        assertEq(stakingRewards.earned(user), expectedFirstPeriodReward);
    }
    function testGetRewardTransfersRewardsAndPreventsDoubleClaim() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        stakingToken.mint(user, stakeAmount);
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // Let rewards accrue for 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedReward = rewardRate * 30 days;

        uint256 userRewardBalanceBefore = rewardsToken.balanceOf(user);

        uint256 contractRewardBalanceBefore = rewardsToken.balanceOf(
            address(stakingRewards)
        );

        // Claim rewards.
        vm.prank(user);
        stakingRewards.getReward();

        // User receives rewards.
        assertEq(
            rewardsToken.balanceOf(user),
            userRewardBalanceBefore + expectedReward
        );

        // Contract balance decreases by the same amount.
        assertEq(
            rewardsToken.balanceOf(address(stakingRewards)),
            contractRewardBalanceBefore - expectedReward
        );

        // Stored rewards must be cleared.
        assertEq(stakingRewards.rewards(user), 0);

        // A second immediate claim must not transfer anything.
        uint256 userRewardBalanceAfterFirstClaim = rewardsToken.balanceOf(user);

        vm.prank(user);
        stakingRewards.getReward();

        assertEq(
            rewardsToken.balanceOf(user),
            userRewardBalanceAfterFirstClaim
        );
    }
    function testUserCanClaimAndContinueEarningRewards() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        stakingToken.mint(user, stakeAmount);
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Start the reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // First 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedFirstReward = rewardRate * 30 days;

        // First claim.
        vm.prank(user);
        stakingRewards.getReward();

        assertEq(rewardsToken.balanceOf(user), expectedFirstReward);

        assertEq(stakingRewards.rewards(user), 0);

        // Stake must remain unchanged.
        assertEq(stakingRewards.balanceOf(user), stakeAmount);

        // Another 30 days pass.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedSecondReward = rewardRate * 30 days;

        // User claims again.
        vm.prank(user);
        stakingRewards.getReward();

        // Total received rewards = first + second period.
        assertEq(
            rewardsToken.balanceOf(user),
            expectedFirstReward + expectedSecondReward
        );

        // Stake still remains unchanged.
        assertEq(stakingRewards.balanceOf(user), stakeAmount);

        // No unclaimed rewards remain immediately after claim.
        assertEq(stakingRewards.rewards(user), 0);
    }
    function testNotifyRewardAmountRevertsForNonOwner() public {
        uint256 reward = 300 ether;

        vm.prank(user);

        vm.expectRevert(
            abi.encodeWithSelector(
                Ownable.OwnableUnauthorizedAccount.selector,
                user
            )
        );

        stakingRewards.notifyRewardAmount(reward);
    }
    function testExitWithdrawsStakeAndClaimsRewards() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        stakingToken.mint(user, stakeAmount);
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // Let rewards accrue for 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedReward = rewardRate * 30 days;

        uint256 userStakingBalanceBefore = stakingToken.balanceOf(user);

        uint256 contractStakingBalanceBefore = stakingToken.balanceOf(
            address(stakingRewards)
        );

        // User exits.
        vm.prank(user);
        stakingRewards.exit();

        // User has withdrawn all stake.
        assertEq(stakingRewards.balanceOf(user), 0);
        assertEq(stakingRewards.totalSupply(), 0);

        // Staking tokens returned to the user.
        assertEq(
            stakingToken.balanceOf(user),
            userStakingBalanceBefore + stakeAmount
        );

        // Staking contract no longer holds the user's stake.
        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            contractStakingBalanceBefore - stakeAmount
        );

        // User receives accrued rewards.
        assertEq(rewardsToken.balanceOf(user), expectedReward);

        // No stored rewards remain after exit.
        assertEq(stakingRewards.rewards(user), 0);
    }
    function testExitWithZeroStakeReverts() public {
        vm.prank(user);

        vm.expectRevert(IStakingRewards.ZeroAmount.selector);

        stakingRewards.exit();
    }
    function testExitAfterRewardPeriodFinished() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        // Give user staking tokens.
        stakingToken.mint(user, stakeAmount);

        // Fund reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);

        stakingRewards.stake(stakeAmount);

        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        uint256 periodFinish = stakingRewards.periodFinish();

        // Move 30 days past the end of the reward period.
        vm.warp(periodFinish + 30 days);

        uint256 expectedReward = rewardRate * stakingRewards.REWARDS_DURATION();

        uint256 userStakingBalanceBefore = stakingToken.balanceOf(user);

        // User exits after the period has finished.
        vm.prank(user);
        stakingRewards.exit();

        // All stake must be returned.
        assertEq(stakingRewards.balanceOf(user), 0);

        assertEq(stakingRewards.totalSupply(), 0);

        assertEq(
            stakingToken.balanceOf(user),
            userStakingBalanceBefore + stakeAmount
        );

        // User receives rewards only for the 300-day period.
        assertEq(rewardsToken.balanceOf(user), expectedReward);

        // No unclaimed rewards remain.
        assertEq(stakingRewards.rewards(user), 0);
    }
    function testExitOfOneUserDoesNotBreakRewardsForAnother() public {
        address user2 = makeAddr("user2");

        uint256 stakeAmount1 = 100 ether;
        uint256 stakeAmount2 = 100 ether;
        uint256 reward = 300 ether;

        // Give users staking tokens.
        stakingToken.mint(user, stakeAmount1);
        stakingToken.mint(user2, stakeAmount2);

        // Fund rewards.
        rewardsToken.mint(address(stakingRewards), reward);

        // User 1 stakes.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount1);
        stakingRewards.stake(stakeAmount1);
        vm.stopPrank();

        // User 2 stakes.
        vm.startPrank(user2);
        stakingToken.approve(address(stakingRewards), stakeAmount2);
        stakingRewards.stake(stakeAmount2);
        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // Both users are staked for 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedFirstPartPerUser = (rewardRate * 30 days) / 2;

        // User 1 exits.
        vm.prank(user);
        stakingRewards.exit();

        // User 1 has completely exited.
        assertEq(stakingRewards.balanceOf(user), 0);

        // User 2 remains the only staker.
        assertEq(stakingRewards.balanceOf(user2), stakeAmount2);

        assertEq(stakingRewards.totalSupply(), stakeAmount2);

        // Another 30 days pass.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedSecondPart = rewardRate * 30 days;

        // User 2 claims rewards.
        vm.prank(user2);
        stakingRewards.getReward();

        uint256 expectedTotalReward = expectedFirstPartPerUser +
            expectedSecondPart;

        assertEq(rewardsToken.balanceOf(user2), expectedTotalReward);

        // User 2's stake remains unchanged.
        assertEq(stakingRewards.balanceOf(user2), stakeAmount2);

        // User 1 received only their share for the first 30 days.
        assertEq(rewardsToken.balanceOf(user), expectedFirstPartPerUser);
    }
    function testMultipleStakesPreserveAccumulatedRewards() public {
        uint256 firstStake = 100 ether;
        uint256 secondStake = 100 ether;
        uint256 reward = 300 ether;

        // Give user enough staking tokens.
        stakingToken.mint(user, firstStake + secondStake);

        // Fund rewards.
        rewardsToken.mint(address(stakingRewards), reward);

        // First stake.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), firstStake + secondStake);

        stakingRewards.stake(firstStake);

        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // First 30 days with 100% of the stake.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedFirstPeriodReward = rewardRate * 30 days;

        // User increases stake by another 100 tokens.
        vm.prank(user);
        stakingRewards.stake(secondStake);

        // Total stake is now 200 tokens.
        assertEq(stakingRewards.balanceOf(user), firstStake + secondStake);

        // Rewards from the first 30 days must be preserved.
        assertEq(stakingRewards.earned(user), expectedFirstPeriodReward);

        // Another 30 days pass.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedSecondPeriodReward = rewardRate * 30 days;

        uint256 expectedTotalReward = expectedFirstPeriodReward +
            expectedSecondPeriodReward;

        // User claims all accumulated rewards.
        vm.prank(user);
        stakingRewards.getReward();

        assertEq(rewardsToken.balanceOf(user), expectedTotalReward);

        // Stake remains unchanged after claim.
        assertEq(stakingRewards.balanceOf(user), firstStake + secondStake);
    }
    function testMultipleUsersStakeAndWithdrawAtDifferentTimes() public {
        address user2 = makeAddr("user2");

        uint256 user1Stake = 100 ether;
        uint256 user2Stake = 100 ether;
        uint256 user1Withdraw = 50 ether;
        uint256 reward = 300 ether;

        // Fund users and reward pool.
        stakingToken.mint(user, user1Stake);
        stakingToken.mint(user2, user2Stake);
        rewardsToken.mint(address(stakingRewards), reward);

        // User1 stakes 100.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), user1Stake);
        stakingRewards.stake(user1Stake);
        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // -------------------------------------------------
        // First 30 days: User1 owns 100% of the stake.
        // -------------------------------------------------

        vm.warp(block.timestamp + 30 days);

        uint256 user1FirstPeriodReward = rewardRate * 30 days;

        // User2 joins with 100 tokens.
        vm.startPrank(user2);
        stakingToken.approve(address(stakingRewards), user2Stake);
        stakingRewards.stake(user2Stake);
        vm.stopPrank();

        // -------------------------------------------------
        // Next 30 days: User1 and User2 each have 50%.
        // -------------------------------------------------

        vm.warp(block.timestamp + 30 days);

        uint256 sharedPeriodReward = (rewardRate * 30 days) / 2;

        // User1 withdraws 50, leaving 50 staked.
        vm.prank(user);
        stakingRewards.withdraw(user1Withdraw);

        assertEq(stakingRewards.balanceOf(user), 50 ether);
        assertEq(stakingRewards.balanceOf(user2), 100 ether);

        // -------------------------------------------------
        // Next 30 days:
        //
        // User1 = 50 / 150 = 1/3
        // User2 = 100 / 150 = 2/3
        // -------------------------------------------------

        vm.warp(block.timestamp + 30 days);

        uint256 thirdPeriodReward = rewardRate * 30 days;

        uint256 user1ThirdPeriodReward = thirdPeriodReward / 3;

        uint256 user2ThirdPeriodReward = thirdPeriodReward -
            user1ThirdPeriodReward;

        // Both users claim.
        vm.prank(user);
        stakingRewards.getReward();

        vm.prank(user2);
        stakingRewards.getReward();

        uint256 expectedUser1Reward = user1FirstPeriodReward +
            sharedPeriodReward +
            user1ThirdPeriodReward;

        uint256 expectedUser2Reward = sharedPeriodReward +
            user2ThirdPeriodReward;

        assertEq(rewardsToken.balanceOf(user), expectedUser1Reward);

        assertEq(rewardsToken.balanceOf(user2), expectedUser2Reward);

        // Final stake balances.
        assertEq(stakingRewards.balanceOf(user), 50 ether);

        assertEq(stakingRewards.balanceOf(user2), 100 ether);

        assertEq(stakingRewards.totalSupply(), 150 ether);
    }
    function testStakeAfterRewardPeriodDoesNotCreateNewRewards() public {
        address user2 = makeAddr("user2");

        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        // Give users staking tokens.
        stakingToken.mint(user, stakeAmount);
        stakingToken.mint(user2, stakeAmount);

        // Fund reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // User1 stakes.
        vm.startPrank(user);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 periodFinish = stakingRewards.periodFinish();

        // Move to the end of the reward period.
        vm.warp(periodFinish);

        uint256 user1RewardAtPeriodEnd = stakingRewards.earned(user);

        // User2 stakes after the reward period has finished.
        vm.startPrank(user2);
        stakingToken.approve(address(stakingRewards), stakeAmount);
        stakingRewards.stake(stakeAmount);
        vm.stopPrank();

        // Move forward another 30 days.
        vm.warp(block.timestamp + 30 days);

        // User1 must not receive additional rewards.
        assertEq(stakingRewards.earned(user), user1RewardAtPeriodEnd);

        // User2 joined after the period ended,
        // so they must have earned nothing.
        assertEq(stakingRewards.earned(user2), 0);

        // Stakes are still correctly recorded.
        assertEq(stakingRewards.balanceOf(user), stakeAmount);

        assertEq(stakingRewards.balanceOf(user2), stakeAmount);

        assertEq(stakingRewards.totalSupply(), stakeAmount * 2);
    }
    function testRevertWhenStakeFailsStateIsUnchanged() public {
        uint256 userTokenBalanceBefore = stakingToken.balanceOf(user);

        uint256 stakeAmount = userTokenBalanceBefore + 1;

        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);

        uint256 totalSupplyBefore = stakingRewards.totalSupply();

        uint256 userStakeBefore = stakingRewards.balanceOf(user);

        uint256 contractTokenBalanceBefore = stakingToken.balanceOf(
            address(stakingRewards)
        );

        vm.expectRevert();

        stakingRewards.stake(stakeAmount);

        vm.stopPrank();

        assertEq(stakingRewards.totalSupply(), totalSupplyBefore);

        assertEq(stakingRewards.balanceOf(user), userStakeBefore);

        assertEq(stakingToken.balanceOf(user), userTokenBalanceBefore);

        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            contractTokenBalanceBefore
        );
    }
    function testRevertWhenNotifyRewardAmountFailsStateIsUnchanged() public {
        uint256 reward = 300 ether;

        // У контракта заведомо недостаточно reward tokens.
        rewardsToken.mint(address(stakingRewards), 100 ether);

        uint256 rewardRateBefore = stakingRewards.rewardRate();

        uint256 periodFinishBefore = stakingRewards.periodFinish();

        uint256 lastUpdateTimeBefore = stakingRewards.lastUpdateTime();

        uint256 rewardPerTokenStoredBefore = stakingRewards
            .rewardPerTokenStored();

        uint256 rewardsBalanceBefore = rewardsToken.balanceOf(
            address(stakingRewards)
        );

        vm.prank(owner);

        vm.expectRevert();

        stakingRewards.notifyRewardAmount(reward);

        // Все ключевые параметры должны остаться неизменными.
        assertEq(stakingRewards.rewardRate(), rewardRateBefore);

        assertEq(stakingRewards.periodFinish(), periodFinishBefore);

        assertEq(stakingRewards.lastUpdateTime(), lastUpdateTimeBefore);

        assertEq(
            stakingRewards.rewardPerTokenStored(),
            rewardPerTokenStoredBefore
        );

        // Баланс reward tokens также не должен измениться.
        assertEq(
            rewardsToken.balanceOf(address(stakingRewards)),
            rewardsBalanceBefore
        );
    }
    function testUnclaimedRewardsSurviveMultipleRewardPeriods() public {
        uint256 stakeAmount = 100 ether;
        uint256 firstReward = 300 ether;
        uint256 secondReward = 600 ether;

        // Give user staking tokens.
        stakingToken.mint(user, stakeAmount);

        // Fund the reward pool for both periods.
        rewardsToken.mint(address(stakingRewards), firstReward + secondReward);

        // User stakes.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);

        stakingRewards.stake(stakeAmount);

        vm.stopPrank();

        // Start first reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(firstReward);

        uint256 firstRewardRate = stakingRewards.rewardRate();

        uint256 firstPeriodFinish = stakingRewards.periodFinish();

        // Move to the end of the first period.
        vm.warp(firstPeriodFinish);

        // Do NOT claim rewards here.

        // Start second reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(secondReward);

        uint256 secondRewardRate = stakingRewards.rewardRate();

        uint256 secondPeriodFinish = stakingRewards.periodFinish();

        // Move to the end of the second period.
        vm.warp(secondPeriodFinish);

        // Claim all accumulated rewards.
        vm.prank(user);
        stakingRewards.getReward();

        // User was the only staker during both periods.
        uint256 expectedReward = (firstRewardRate *
            stakingRewards.REWARDS_DURATION()) +
            (secondRewardRate * stakingRewards.REWARDS_DURATION());

        assertEq(rewardsToken.balanceOf(user), expectedReward);

        // No rewards should remain recorded after claim.
        assertEq(stakingRewards.rewards(user), 0);

        // Stake must remain unchanged.
        assertEq(stakingRewards.balanceOf(user), stakeAmount);
    }
    function testRewardRoundingBehavior() public {
        uint256 stakeAmount = 100 ether;
        uint256 reward = 300 ether;

        // Give user staking tokens.
        stakingToken.mint(user, stakeAmount);

        // Fund reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // User stakes.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);

        stakingRewards.stake(stakeAmount);

        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        uint256 expectedDistributedReward = rewardRate *
            stakingRewards.REWARDS_DURATION();

        uint256 expectedRemainder = reward - expectedDistributedReward;

        // Move to the end of the reward period.
        vm.warp(stakingRewards.periodFinish());

        // User claims rewards.
        vm.prank(user);
        stakingRewards.getReward();

        // User receives exactly the amount that can
        // be distributed using the integer rewardRate.
        assertEq(rewardsToken.balanceOf(user), expectedDistributedReward);

        // The rounding remainder stays in the contract.
        assertEq(
            rewardsToken.balanceOf(address(stakingRewards)),
            expectedRemainder
        );

        // Explicitly confirm that the remainder is
        // the result of integer division.
        assertEq(expectedRemainder, reward % stakingRewards.REWARDS_DURATION());
    }
    function testNotifyRewardAmountWithRewardRateZero() public {
        uint256 stakeAmount = 100 ether;
        uint256 smallReward = 1 wei;

        // Give user staking tokens.
        stakingToken.mint(user, stakeAmount);

        // Fund reward pool with a very small reward.
        rewardsToken.mint(address(stakingRewards), smallReward);

        // User stakes.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);

        stakingRewards.stake(stakeAmount);

        vm.stopPrank();

        uint256 periodFinishBefore = stakingRewards.periodFinish();

        // Start reward period with a reward too small
        // to produce a non-zero rewardRate.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(smallReward);

        // Integer division produces rewardRate == 0.
        assertEq(stakingRewards.rewardRate(), 0);

        // But the reward period still starts.
        assertGt(stakingRewards.periodFinish(), periodFinishBefore);

        // Move to the end of the period.
        vm.warp(stakingRewards.periodFinish());

        // No rewards should accrue.
        assertEq(stakingRewards.earned(user), 0);

        // The small reward remains in the contract.
        assertEq(rewardsToken.balanceOf(address(stakingRewards)), smallReward);
    }
    function testStakeAgainAfterClaimingRewards() public {
        uint256 firstStake = 100 ether;
        uint256 secondStake = 100 ether;
        uint256 reward = 300 ether;

        // Give user enough staking tokens.
        stakingToken.mint(user, firstStake + secondStake);

        // Fund reward pool.
        rewardsToken.mint(address(stakingRewards), reward);

        // First stake.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), firstStake + secondStake);

        stakingRewards.stake(firstStake);

        vm.stopPrank();

        // Start reward period.
        vm.prank(owner);
        stakingRewards.notifyRewardAmount(reward);

        uint256 rewardRate = stakingRewards.rewardRate();

        // First 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedFirstReward = rewardRate * 30 days;

        // Claim accumulated rewards.
        vm.prank(user);
        stakingRewards.getReward();

        assertEq(rewardsToken.balanceOf(user), expectedFirstReward);

        assertEq(stakingRewards.rewards(user), 0);

        // Stake another 100 tokens.
        vm.prank(user);
        stakingRewards.stake(secondStake);

        assertEq(stakingRewards.balanceOf(user), firstStake + secondStake);

        // Another 30 days.
        vm.warp(block.timestamp + 30 days);

        uint256 expectedSecondReward = rewardRate * 30 days;

        // Claim again.
        vm.prank(user);
        stakingRewards.getReward();

        // Both reward periods must be received.
        assertEq(
            rewardsToken.balanceOf(user),
            expectedFirstReward + expectedSecondReward
        );

        // Stake remains unchanged.
        assertEq(stakingRewards.balanceOf(user), firstStake + secondStake);
    }
    function testFuzzStake(uint256 amount) public {
        amount = bound(amount, 1, 1_000_000 ether);

        uint256 userBalanceBefore = stakingToken.balanceOf(user);

        uint256 contractBalanceBefore = stakingToken.balanceOf(
            address(stakingRewards)
        );

        // Ensure the user has enough tokens.
        if (userBalanceBefore < amount) {
            stakingToken.mint(user, amount - userBalanceBefore);

            userBalanceBefore = stakingToken.balanceOf(user);
        }

        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), amount);

        stakingRewards.stake(amount);

        vm.stopPrank();

        assertEq(stakingRewards.balanceOf(user), amount);

        assertEq(stakingRewards.totalSupply(), amount);

        assertEq(stakingToken.balanceOf(user), userBalanceBefore - amount);

        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            contractBalanceBefore + amount
        );
    }
    function testFuzzWithdraw(
        uint256 stakeAmount,
        uint256 withdrawAmount
    ) public {
        // Ограничиваем первоначальный stake.
        stakeAmount = bound(stakeAmount, 1, 1_000_000 ether);

        // Withdraw не может быть больше stake.
        withdrawAmount = bound(withdrawAmount, 1, stakeAmount);

        uint256 userBalanceBefore = stakingToken.balanceOf(user);

        uint256 contractBalanceBefore = stakingToken.balanceOf(
            address(stakingRewards)
        );

        // Убеждаемся, что у пользователя достаточно токенов.
        if (userBalanceBefore < stakeAmount) {
            stakingToken.mint(user, stakeAmount - userBalanceBefore);

            userBalanceBefore = stakingToken.balanceOf(user);
        }

        // Stake.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);

        stakingRewards.stake(stakeAmount);

        // Withdraw.
        stakingRewards.withdraw(withdrawAmount);

        vm.stopPrank();

        // Проверяем внутренний staking balance.
        assertEq(stakingRewards.balanceOf(user), stakeAmount - withdrawAmount);

        // Проверяем totalSupply.
        assertEq(stakingRewards.totalSupply(), stakeAmount - withdrawAmount);

        // После stake пользователь потерял stakeAmount,
        // после withdraw получил withdrawAmount обратно.
        assertEq(
            stakingToken.balanceOf(user),
            userBalanceBefore - stakeAmount + withdrawAmount
        );

        // Контракт получил stakeAmount и вернул withdrawAmount.
        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            contractBalanceBefore + stakeAmount - withdrawAmount
        );
    }
    function testFuzzRevertWhenWithdrawAmountExceedsStake(
        uint256 stakeAmount,
        uint256 extraAmount
    ) public {
        stakeAmount = bound(stakeAmount, 1, 1_000_000 ether);

        // extraAmount минимум 1, поэтому withdrawAmount > stakeAmount.
        extraAmount = bound(extraAmount, 1, 1_000_000 ether);

        uint256 withdrawAmount = stakeAmount + extraAmount;

        uint256 userBalanceBefore = stakingToken.balanceOf(user);

        if (userBalanceBefore < stakeAmount) {
            stakingToken.mint(user, stakeAmount - userBalanceBefore);

            userBalanceBefore = stakingToken.balanceOf(user);
        }

        // User stakes.
        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), stakeAmount);

        stakingRewards.stake(stakeAmount);

        vm.stopPrank();

        // Save state after successful stake.
        uint256 userStakeBefore = stakingRewards.balanceOf(user);

        uint256 totalSupplyBefore = stakingRewards.totalSupply();

        uint256 userTokenBalanceBefore = stakingToken.balanceOf(user);

        uint256 contractTokenBalanceBefore = stakingToken.balanceOf(
            address(stakingRewards)
        );

        // Withdraw more than staked must revert.
        vm.prank(user);

        vm.expectRevert(IStakingRewards.InsufficientStakeBalance.selector);

        stakingRewards.withdraw(withdrawAmount);

        // State must remain unchanged.
        assertEq(stakingRewards.balanceOf(user), userStakeBefore);

        assertEq(stakingRewards.totalSupply(), totalSupplyBefore);

        assertEq(stakingToken.balanceOf(user), userTokenBalanceBefore);

        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            contractTokenBalanceBefore
        );
    }
}
