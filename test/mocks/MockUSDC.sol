// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockUSDC is ERC20 {
    constructor(address buyer) ERC20("Mock USDC", "USDC") {
        _mint(buyer, 100e6);
    }

    function decimals() public pure override returns (uint8) {
        return 6;
    }
}
