# Contracts

Solidity smart contracts for a **crypto trading token** ecosystem: an upgradeable ERC-20 with trading controls and anti-bot protections, plus a presale contract for public and private token sales settled in stablecoins (e.g. USDT) with vesting and TGE unlock.

## Overview

This repo holds the on-chain pieces for launching and distributing a tradeable token—buying during presale, claiming on a vesting schedule, and transferring on secondary markets with configurable limits (max transaction/wallet, cooldowns, trading pause, and flash-loan safeguards).

## Contracts

| Contract | Purpose |
|----------|---------|
| `TestCoin.sol` | Main tradeable token (UUPS upgradeable) with trading toggles and anti-bot / MEV-style protections |
| `Presale.sol` | Token presale: USDT (or other ERC-20) investment, caps, public/private rounds, vesting, and claims |
| `USDT.sol` | Test stablecoin used as the presale payment asset |
| `TestToken.sol` | Generic mintable ERC-20 for testing |

Built with **Solidity ^0.8.27** and **OpenZeppelin** (upgradeable proxies where noted).
