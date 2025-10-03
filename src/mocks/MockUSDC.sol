// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";

/// @title MockUSDC
/// @notice Mock USDC token with EIP-2612 permit support for testing
/// @dev Implements permit functionality to enable gasless approvals
contract MockUSDC is ERC20, ERC20Permit {
    uint8 private constant DECIMALS = 6; // USDC uses 6 decimals

    constructor() ERC20("USD Coin", "USDC") ERC20Permit("USD Coin") {}

    /// @notice Mint tokens to an address (for testing only)
    /// @param to Recipient address
    /// @param amount Amount to mint (in token units with 6 decimals)
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    /// @notice Override decimals to match USDC's 6 decimals
    function decimals() public pure override returns (uint8) {
        return DECIMALS;
    }
}
