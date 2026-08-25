// SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {
    ReentrancyGuard
} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {
    SafeERC20
} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IStakingRewards} from "./IStakingRewards.sol";

/// @title StakingRewards
/// @notice Lets users stake an LP token and earn a reward token distributed linearly
///         over a fixed reward period.
/// @dev Modernized Synthetix-style staking. Rewards accrue to users in proportion to
///      their share of the total staked supply. The owner can fund a new reward period
///      at any time, including restarting one with only the undistributed leftovers.
///      All mutative entry points are protected against reentrancy via {ReentrancyGuard}.
contract StakingRewards is IStakingRewards, Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @notice The token that users stake in this contract.
    IERC20 public immutable stakingToken;

    /// @notice The token that is paid out to stakers as rewards.
    IERC20 public immutable rewardsToken;

    /// @notice The fixed duration of every reward period, in seconds.
    uint256 public constant REWARDS_DURATION = 300 days;

    uint256 public constant PRECISION = 1e18;

    /// @notice The timestamp at which the current reward period ends.
    uint256 public periodFinish;

    /// @notice The amount of reward tokens distributed to the pool per second.
    uint256 public rewardRate;

    /// @notice The timestamp of the most recent reward accrual update.
    uint256 public lastUpdateTime;

    /// @notice The cumulative reward per staked token, scaled by 1e18.
    uint256 public rewardPerTokenStored;

    /// @notice The stored `rewardPerToken` value at which each user's rewards were last updated.
    mapping(address => uint256) public userRewardPerTokenPaid;

    /// @notice The unclaimed reward balance of each user, in reward token units.
    mapping(address => uint256) public rewards;

    /// @notice The total amount of staked tokens.
    uint256 private _totalSupply;

    /// @notice The staked token balance of each user.
    mapping(address => uint256) private _balances;

    /// @notice Sets the owner, staking token, and reward token.
    /// @dev Reverts with {ZeroAddress} if any of the supplied addresses is the zero address.
    /// @param initialOwner The account granted `onlyOwner` privileges.
    /// @param _stakingToken The token users will stake.
    /// @param _rewardsToken The token paid out as rewards.
    constructor(
        address initialOwner,
        address _stakingToken,
        address _rewardsToken
    ) Ownable(initialOwner) {
        if (
            initialOwner == address(0) ||
            _stakingToken == address(0) ||
            _rewardsToken == address(0)
        ) {
            revert ZeroAddress();
        }
        stakingToken = IERC20(_stakingToken);
        rewardsToken = IERC20(_rewardsToken);
    }

    /// @notice Refreshes the reward accounting for an account before the guarded action executes.
    /// @dev Recomputes `rewardPerTokenStored` and `lastUpdateTime`, then persists the
    ///      account's accrued rewards and paid snapshot. Skips the per-account writes when
    ///      `account` is the zero address.
    /// @param account The account whose reward state is refreshed.
    modifier updateReward(address account) {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = lastTimeRewardApplicable();
        if (account != address(0)) {
            rewards[account] = earned(account);
            userRewardPerTokenPaid[account] = rewardPerTokenStored;
        }
        _;
    }

    /// @notice Returns the total amount of staked tokens.
    /// @return The total staked supply.
    function totalSupply() external view returns (uint256) {
        return _totalSupply;
    }

    /// @notice Returns the staked balance of an account.
    /// @param account The account to query.
    /// @return The amount of staked tokens held by `account`.
    function balanceOf(address account) external view returns (uint256) {
        return _balances[account];
    }

    /// @notice Returns the timestamp up to which rewards are currently accruing.
    /// @dev Clamped to `periodFinish` so that rewards stop accruing once the period ends.
    /// @return The timestamp until which rewards are applicable.
    function lastTimeRewardApplicable() public view returns (uint256) {
        return block.timestamp < periodFinish ? block.timestamp : periodFinish;
    }

    /// @notice Returns the cumulative reward per staked token, scaled by 1e18.
    /// @dev Returns the stored value unchanged when no tokens are staked.
    /// @return The current reward per staked token.
    function rewardPerToken() public view returns (uint256) {
        if (_totalSupply == 0) {
            return rewardPerTokenStored;
        }
        return
            rewardPerTokenStored +
            ((lastTimeRewardApplicable() - lastUpdateTime) *
                rewardRate *
                PRECISION) /
            _totalSupply;
    }

    /// @notice Returns the total reward earned by an account, including its unclaimed balance.
    /// @param account The account to query.
    /// @return The total reward earned by `account`.
    function earned(address account) public view returns (uint256) {
        return
            ((_balances[account] *
                (rewardPerToken() - userRewardPerTokenPaid[account])) / PRECISION) +
            rewards[account];
    }

    /// @notice Stakes `amount` of the staking token on behalf of the caller.
    /// @dev Non-reentrant. Reverts with {ZeroAmount} if `amount` is zero.
    /// @param amount The amount of staking tokens to stake.
    function stake(
        uint256 amount
    ) external nonReentrant updateReward(msg.sender) {
        if (amount == 0) revert ZeroAmount();
        _totalSupply += amount;
        _balances[msg.sender] += amount;
        stakingToken.safeTransferFrom(msg.sender, address(this), amount);
        emit Staked(msg.sender, amount);
    }

    /// @notice Withdraws `amount` of staked tokens back to the caller.
    /// @dev Non-reentrant. Reverts with {ZeroAmount} if `amount` is zero.
    /// @param amount The amount of staked tokens to withdraw.
    function withdraw(
        uint256 amount
    ) public nonReentrant updateReward(msg.sender) {
        if (amount == 0) revert ZeroAmount();
        if (amount > _balances[msg.sender]) {
            revert InsufficientStakeBalance();
        }
        _totalSupply -= amount;
        _balances[msg.sender] -= amount;
        stakingToken.safeTransfer(msg.sender, amount);
        emit Withdrawn(msg.sender, amount);
    }

    /// @notice Pays out all earned rewards to the caller.
    /// @dev Non-reentrant. Emits {RewardPaid} only when the reward amount is non-zero.
    function getReward() public nonReentrant updateReward(msg.sender) {
        uint256 reward = rewards[msg.sender];
        if (reward > 0) {
            rewards[msg.sender] = 0;
            rewardsToken.safeTransfer(msg.sender, reward);
            emit RewardPaid(msg.sender, reward);
        }
    }

    /// @notice Withdraws the caller's entire stake and claims all earned rewards.
    function exit() external {
        withdraw(_balances[msg.sender]);
        getReward();
    }

    /// @notice Starts a new reward period funded with `reward` plus any undistributed
    ///         rewards left over from the current period.
    /// @dev Only callable by the owner. Passing `reward` equal to zero restarts the period
    ///      using only the leftover rewards. Reverts with {InsufficientRewardBalance} if the
    ///      contract's reward balance cannot cover the resulting reward rate.
    /// @param reward The additional reward tokens funding the new period.
    function notifyRewardAmount(
        uint256 reward
    ) external onlyOwner updateReward(address(0)) {
        uint256 totalReward;

        if (block.timestamp >= periodFinish) {
            totalReward = reward;
        } else {
            uint256 remainingTime = periodFinish - block.timestamp;

            uint256 leftoverRewards = remainingTime * rewardRate;

            totalReward = reward + leftoverRewards;
        }

        uint256 availableBalance = rewardsToken.balanceOf(address(this));

        if (availableBalance < totalReward) {
            revert InsufficientRewardBalance(availableBalance, totalReward);
        }

        rewardRate = totalReward / REWARDS_DURATION;

        lastUpdateTime = block.timestamp;
        periodFinish = block.timestamp + REWARDS_DURATION;

        emit RewardAdded(reward);
    }
}
