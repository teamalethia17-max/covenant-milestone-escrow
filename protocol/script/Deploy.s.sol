// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";
import { MilestoneEscrow } from "../src/MilestoneEscrow.sol";
import { MockERC20 } from "../src/mocks/MockERC20.sol";

/// @notice Deploys the escrow and a mintable test token.
/// @dev Test token only. Do not point this at a network where the token could be treated as valuable.
contract Deploy is Script {
    function run() external {
        vm.startBroadcast();
        MockERC20 token = new MockERC20("Mock Dollar", "mUSD");
        MilestoneEscrow escrow = new MilestoneEscrow();
        vm.stopBroadcast();

        console2.log("MockERC20", address(token));
        console2.log("MilestoneEscrow", address(escrow));
    }
}
