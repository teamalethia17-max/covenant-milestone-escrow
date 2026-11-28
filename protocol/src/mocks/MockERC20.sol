// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { ERC20 } from "openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";

/// @title MockERC20
/// @notice Mintable test token. Anyone can mint. Never deploy this as a valued asset.
/// @dev Six decimals so local examples read like a stablecoin. The escrow itself
///      is decimal-agnostic and accounts in raw token units.
contract MockERC20 is ERC20 {
    constructor(string memory name_, string memory symbol_) ERC20(name_, symbol_) {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function decimals() public pure override returns (uint8) {
        return 6;
    }
}
