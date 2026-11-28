// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";
import { IMilestoneEscrow } from "../src/interfaces/IMilestoneEscrow.sol";
import { MilestoneEscrow } from "../src/MilestoneEscrow.sol";
import { MockERC20 } from "../src/mocks/MockERC20.sol";

/// @notice Full local workflow against the well-known Anvil development keys.
///         Those keys are public. Never fund them on a live network.
///
/// Default Anvil addresses:
/// - payer     0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
/// - recipient 0x70997970C51812dc3A010C7d01b50e0d17dc79C8
/// - resolver  0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC
contract ExampleWorkflow is Script {
    uint256 internal constant PAYER_KEY = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
    uint256 internal constant RECIPIENT_KEY = 0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;
    uint256 internal constant RESOLVER_KEY = 0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a;

    function run() external {
        address payer = vm.addr(PAYER_KEY);
        address recipient = vm.addr(RECIPIENT_KEY);
        address resolver = vm.addr(RESOLVER_KEY);

        vm.startBroadcast(PAYER_KEY);
        MockERC20 token = new MockERC20("Mock Dollar", "mUSD");
        MilestoneEscrow escrow = new MilestoneEscrow();
        token.mint(payer, 22_000e6);
        token.approve(address(escrow), type(uint256).max);

        string[] memory descriptions = new string[](2);
        descriptions[0] = "ipfs://discovery";
        descriptions[1] = "ipfs://build";
        uint256[] memory amounts = new uint256[](2);
        amounts[0] = 7_000e6;
        amounts[1] = 15_000e6;

        uint256 id = escrow.createEscrow(
            recipient, resolver, address(token), 22_000e6, uint64(block.timestamp + 30 days), 7 days, descriptions, amounts
        );
        escrow.fund(id);
        vm.stopBroadcast();

        vm.startBroadcast(RECIPIENT_KEY);
        escrow.submitMilestone(id, 1);
        vm.stopBroadcast();

        vm.startBroadcast(PAYER_KEY);
        escrow.approveMilestone(id, 1);
        vm.stopBroadcast();

        vm.startBroadcast(RECIPIENT_KEY);
        escrow.submitMilestone(id, 2);
        vm.stopBroadcast();

        vm.startBroadcast(PAYER_KEY);
        escrow.raiseDispute(id, 2);
        vm.stopBroadcast();

        vm.startBroadcast(RESOLVER_KEY);
        escrow.resolveDispute(id, 2, false);
        vm.stopBroadcast();

        IMilestoneEscrow.EscrowView memory view_ = escrow.getEscrow(id);
        console2.log("MockERC20", address(token));
        console2.log("MilestoneEscrow", address(escrow));
        console2.log("escrowId", id);
        console2.log("released", view_.totalReleased);
        console2.log("refunded", view_.totalRefunded);
        console2.log("remaining", view_.remaining);
    }
}
