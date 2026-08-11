// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/// @title IStakingRewards
/// @notice Interface for the {StakingRewards} contract.
interface IStakingRewards {
    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardPaid(address indexed user, uint256 reward);
    event RewardAdded(uint256 reward);

    error ZeroAmount();
    error ZeroAddress();
    error InsufficientStakeBalance();
    error InsufficientRewardBalance(uint256 available, uint256 required);

    function lastTimeRewardApplicable() external view returns (uint256);
    function rewardPerToken() external view returns (uint256);
    function earned(address account) external view returns (uint256);
    function totalSupply() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);

    function stake(uint256 amount) external;
    function withdraw(uint256 amount) external;
    function getReward() external;
    function exit() external;
    function notifyRewardAmount(uint256 reward) external;
}
