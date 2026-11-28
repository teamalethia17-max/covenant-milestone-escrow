// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IMilestoneEscrow } from "../src/interfaces/IMilestoneEscrow.sol";
import { EscrowTestBase } from "./Base.t.sol";

/// @notice One readable walkthrough of the local test-account workflow.
///         No real wallet and no real funds are involved.
contract ExampleWorkflowTest is EscrowTestBase {
    function test_example_discoveryBuildAndDisputedLaunch() public {
        uint256 id = _createFunded();

        // Recipient delivers discovery. Payer approves. Only that tranche moves.
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(payer);
        escrow.approveMilestone(id, 1);
        assertEq(token.balanceOf(recipient), M1);
        assertEq(escrow.remainingBalance(id), TOTAL - M1);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.PARTIALLY_RELEASED));

        // Build is delivered and then disputed by the payer before the review
        // window ends, so the timeout release can no longer fire.
        vm.prank(recipient);
        escrow.submitMilestone(id, 2);
        vm.prank(payer);
        escrow.raiseDispute(id, 2);
        vm.warp(block.timestamp + reviewPeriod);
        vm.prank(recipient);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.DISPUTED
            )
        );
        escrow.claimAfterReviewTimeout(id, 2);

        // The named resolver refunds the disputed tranche to the payer.
        // Launch was never submitted; after the deadline anyone may refund it.
        vm.prank(resolver);
        escrow.resolveDispute(id, 2, false);
        vm.warp(deadline + 1);
        vm.prank(outsider);
        escrow.refundUnsubmitted(id, 3);

        IMilestoneEscrow.EscrowView memory v = escrow.getEscrow(id);
        assertEq(uint256(v.status), uint256(IMilestoneEscrow.EscrowStatus.COMPLETED));
        assertEq(v.totalDeposited, TOTAL);
        assertEq(v.totalReleased, M1);
        assertEq(v.totalRefunded, M2 + M3);
        assertEq(v.remaining, 0);
        assertEq(token.balanceOf(address(escrow)), 0);
        assertEq(token.balanceOf(recipient), M1);
        assertEq(v.totalDeposited, v.totalReleased + v.totalRefunded + v.remaining);
    }
}
