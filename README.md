StakingRewards

A Synthetix-style ERC20 staking rewards contract written in Solidity 0.8.27.

Overview

`StakingRewards` allows users to stake an ERC20 token and earn rewards in another ERC20 token.

Rewards are distributed linearly over a fixed 300-day reward period.

The contract uses a Synthetix-style reward accounting model based on:

* `rewardRate`
* `rewardPerToken`
* `userRewardPerTokenPaid`
* `earned`
* fixed reward periods
* owner-controlled reward funding

A new reward period can be started at any time by the contract owner using `notifyRewardAmount()`.

Reward Model

The reward period has a fixed duration of:

300 days

The owner funds the contract with reward tokens and calls:

```solidity
notifyRewardAmount(reward)
```

When a new period is started while a previous period is still active, the undistributed portion of the current reward schedule is carried over and combined with the newly supplied reward amount.

When the current period has ended, a new period starts using the newly supplied reward amount.

The contract does not automatically start or restart reward periods.

Main Functions

Users

```solidity
stake(uint256 amount)
```

Stake the configured staking token.

```solidity
withdraw(uint256 amount)
```

Withdraw staked tokens.

```solidity
getReward()
```

Claim accumulated reward tokens.

```solidity
exit()
```

Withdraw the entire stake and claim accumulated rewards.

Owner

```solidity
notifyRewardAmount(uint256 reward)
```

Start or restart a reward period.

The owner must ensure that the contract has sufficient reward-token balance before starting a reward period.

Project Structure

```text
.
├── src/
│   ├── StakingRewards.sol
│   └── IStakingRewards.sol
│
├── README.md
├── LICENSE
└── .gitignore
```

Security

The contract uses OpenZeppelin components including:

* `Ownable`
* `ReentrancyGuard`
* `SafeERC20`

Arithmetic safety is provided by Solidity 0.8.27 checked arithmetic.

The project is currently under development and testing.

This repository should not be considered production-ready until testing and an independent security audit have been completed.

Testing

Automated tests are planned and will be added to the repository before deployment.

License

This project is licensed under the MIT License. See [`LICENSE`](./LICENSE).
