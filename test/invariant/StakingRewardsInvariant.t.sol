// SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {Test} from "forge-std/Test.sol";

import {StakingRewards} from "../../src/StakingRewards.sol";
import {MockERC20} from "../mocks/MockERC20.sol";

contract Handler is Test {
    StakingRewards public stakingRewards;
    MockERC20 public stakingToken;

    address[] public users;

    MockERC20 public rewardsToken;
    address public owner;

    uint256 public totalRewardsAdded;

    mapping(address => uint256) public totalRewardsClaimed;
    mapping(address => uint256) public earnedAfterPeriodFinish;

    constructor(
        StakingRewards _stakingRewards,
        MockERC20 _stakingToken,
        MockERC20 _rewardsToken,
        address _owner,
        address[] memory _users
    ) {
        stakingRewards = _stakingRewards;
        stakingToken = _stakingToken;
        rewardsToken = _rewardsToken;
        owner = _owner;
        users = _users;
    }

    function stake(uint256 userSeed, uint256 amount) public {
        address user = users[userSeed % users.length];

        amount = bound(amount, 1, 1_000_000 ether);

        uint256 balance = stakingToken.balanceOf(user);

        if (balance < amount) {
            stakingToken.mint(user, amount - balance);
        }

        uint256 userStakeBefore = stakingRewards.balanceOf(user);

        uint256 totalSupplyBefore = stakingRewards.totalSupply();

        uint256 userTokenBalanceBefore = stakingToken.balanceOf(user);

        uint256 contractTokenBalanceBefore = stakingToken.balanceOf(
            address(stakingRewards)
        );

        vm.startPrank(user);

        stakingToken.approve(address(stakingRewards), amount);

        uint256 earnedBefore = stakingRewards.earned(user);

        stakingRewards.stake(amount);

        vm.stopPrank();

        assertEq(stakingRewards.balanceOf(user), userStakeBefore + amount);

        assertEq(stakingRewards.totalSupply(), totalSupplyBefore + amount);

        assertEq(stakingToken.balanceOf(user), userTokenBalanceBefore - amount);

        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            contractTokenBalanceBefore + amount
        );

        uint256 earnedAfter = stakingRewards.earned(user);

        assertGe(earnedAfter, earnedBefore);
    }

    function withdraw(uint256 userSeed, uint256 amount) public {
        address user = users[userSeed % users.length];

        uint256 stakedBalance = stakingRewards.balanceOf(user);

        if (stakedBalance == 0) {
            return;
        }

        amount = bound(amount, 1, stakedBalance);

        uint256 userStakeBefore = stakingRewards.balanceOf(user);

        uint256 totalSupplyBefore = stakingRewards.totalSupply();

        uint256 userTokenBalanceBefore = stakingToken.balanceOf(user);

        uint256 contractTokenBalanceBefore = stakingToken.balanceOf(
            address(stakingRewards)
        );

        uint256 earnedBefore = stakingRewards.earned(user);

        vm.prank(user);
        stakingRewards.withdraw(amount);

        assertEq(stakingRewards.balanceOf(user), userStakeBefore - amount);

        assertEq(stakingRewards.totalSupply(), totalSupplyBefore - amount);

        assertEq(stakingToken.balanceOf(user), userTokenBalanceBefore + amount);

        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            contractTokenBalanceBefore - amount
        );

        uint256 earnedAfter = stakingRewards.earned(user);

        assertGe(earnedAfter, earnedBefore);
    }
    function notifyRewardAmount(uint256 amount) public {
        amount = bound(amount, 1 ether, 1_000_000 ether);

        uint256 rewardBalanceBefore = rewardsToken.balanceOf(
            address(stakingRewards)
        );

        uint256 periodFinishBefore = stakingRewards.periodFinish();

        uint256 oldRewardRate = stakingRewards.rewardRate();

        uint256 totalRewardsAddedBefore = totalRewardsAdded;

        uint256 expectedRewardRate;

        if (block.timestamp >= periodFinishBefore) {
            expectedRewardRate = amount / 300 days;
        } else {
            uint256 remaining = periodFinishBefore - block.timestamp;

            uint256 leftover = remaining * oldRewardRate;

            expectedRewardRate = (amount + leftover) / 300 days;
        }

        rewardsToken.mint(address(stakingRewards), amount);

        vm.prank(owner);
        stakingRewards.notifyRewardAmount(amount);

        totalRewardsAdded = totalRewardsAddedBefore + amount;

        assertEq(
            rewardsToken.balanceOf(address(stakingRewards)),
            rewardBalanceBefore + amount
        );

        assertEq(stakingRewards.rewardRate(), expectedRewardRate);

        assertEq(stakingRewards.periodFinish(), block.timestamp + 300 days);

        assertEq(stakingRewards.lastUpdateTime(), block.timestamp);

        assertGe(stakingRewards.periodFinish(), periodFinishBefore);

        assertEq(totalRewardsAdded, totalRewardsAddedBefore + amount);
    }
    function getReward(uint256 userSeed) public {
        address user = users[userSeed % users.length];

        uint256 userStakeBefore = stakingRewards.balanceOf(user);

        uint256 totalSupplyBefore = stakingRewards.totalSupply();

        uint256 rewardBalanceBefore = rewardsToken.balanceOf(user);

        vm.prank(user);
        stakingRewards.getReward();

        uint256 rewardBalanceAfter = rewardsToken.balanceOf(user);

        totalRewardsClaimed[user] += rewardBalanceAfter - rewardBalanceBefore;

        assertEq(stakingRewards.balanceOf(user), userStakeBefore);

        assertEq(stakingRewards.totalSupply(), totalSupplyBefore);
    }
    function warp(uint256 timePassed) public {
        timePassed = bound(timePassed, 1, 30 days);

        vm.warp(block.timestamp + timePassed);
    }
    function warpPastPeriodFinish() public {
        uint256 periodFinish = stakingRewards.periodFinish();

        if (periodFinish == 0) {
            return;
        }

        if (block.timestamp <= periodFinish) {
            vm.warp(periodFinish + 1);
        }
    }
    function checkRewardsStopAfterPeriodFinish(
        uint256 userSeed,
        uint256 extraTime
    ) public {
        address user = users[userSeed % users.length];

        uint256 periodFinish = stakingRewards.periodFinish();

        if (periodFinish == 0) {
            return;
        }

        if (block.timestamp < periodFinish) {
            vm.warp(periodFinish);
        }

        uint256 earnedAtFinish = stakingRewards.earned(user);

        extraTime = bound(extraTime, 1, 365 days);

        vm.warp(block.timestamp + extraTime);

        uint256 earnedLater = stakingRewards.earned(user);

        assertEq(earnedLater, earnedAtFinish);
    }
}

contract StakingRewardsInvariantTest is Test {
    StakingRewards public stakingRewards;
    MockERC20 public stakingToken;
    MockERC20 public rewardsToken;

    Handler public handler;

    address[] public users;

    address public owner;

    function setUp() public {
        owner = makeAddr("owner");

        users.push(makeAddr("user1"));
        users.push(makeAddr("user2"));
        users.push(makeAddr("user3"));

        owner = makeAddr("owner");

        stakingToken = new MockERC20("Staking Token", "STK");

        rewardsToken = new MockERC20("Reward Token", "RWD");

        stakingRewards = new StakingRewards(
            owner,
            address(stakingToken),
            address(rewardsToken)
        );

        handler = new Handler(
            stakingRewards,
            stakingToken,
            rewardsToken,
            owner,
            users
        );

        targetContract(address(handler));
    }

    function invariantTotalSupplyEqualsSumOfBalances() public view {
        uint256 totalUserBalances;

        for (uint256 i = 0; i < users.length; i++) {
            totalUserBalances += stakingRewards.balanceOf(users[i]);
        }

        assertEq(stakingRewards.totalSupply(), totalUserBalances);
    }
    function invariantStakingTokenBalanceEqualsTotalSupply() public view {
        assertEq(
            stakingToken.balanceOf(address(stakingRewards)),
            stakingRewards.totalSupply()
        );
    }
    function invariantEarnedDoesNotExceedRewardTokenBalance() public view {
        uint256 totalEarned;

        for (uint256 i = 0; i < users.length; i++) {
            totalEarned += stakingRewards.earned(users[i]);
        }

        assertLe(totalEarned, rewardsToken.balanceOf(address(stakingRewards)));
    }
    function invariantRewardsAreNeverOverDistributed() public view {
        uint256 totalClaimed;
        uint256 totalClaimable;

        for (uint256 i = 0; i < users.length; i++) {
            address user = users[i];

            totalClaimed += handler.totalRewardsClaimed(user);

            totalClaimable += stakingRewards.earned(user);
        }

        assertLe(totalClaimed + totalClaimable, handler.totalRewardsAdded());
    }
}
