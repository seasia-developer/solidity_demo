// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract USDT is ERC20, ERC20Permit, Ownable {
    uint8 private _decimals;

    constructor()
        ERC20("Tether","USDT")
        ERC20Permit("Tether")
        Ownable(msg.sender)
    {
        _decimals = 6;
        _mint(msg.sender, 100000000000000000 * 10 ** 6); 
    }

    function decimals() public view override returns (uint8) {
        return _decimals;
    }
}