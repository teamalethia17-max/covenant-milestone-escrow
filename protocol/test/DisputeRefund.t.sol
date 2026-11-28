// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IMilestoneEscrow } from "../src/interfaces/IMilestoneEscrow.sol";
import { EscrowTestBase } from "./Base.t.sol";

contract DisputeRefundTest is EscrowTestBase {
    function test_eitherPartyCanDisputeSubmittedWork() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);

        vm.prank(outsider);
        vm.expectRevert(IMilestoneEscrow.NotParty.selector);
        escrow.raiseDispute(id, 1);

        vm.expectEmit(true, true, true, true, address(escrow));
        emit IMilestoneEscrow.DisputeRaised(id, 1, payer);
        vm.prank(payer);
        escrow.raiseDispute(id, 1);

        assertEq(uint256(escrow.getMilestone(id, 1).status), uint256(IMilestoneEscrow.MilestoneStatus.DISPUTED));
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.DISPUTED));
    }

    function test_recipientCanDisputeAndPayerCannotApproveWhileDisputed() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 2);
        vm.prank(recipient);
        escrow.raiseDispute(id, 2);

        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.DISPUTED
            )
        );
        escrow.approveMilestone(id, 2);

        vm.warp(block.timestamp + reviewPeriod);
        vm.prank(outsider);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.DISPUTED
            )
        );
        escrow.claimAfterReviewTimeout(id, 2);
        assertEq(token.balanceOf(recipient), 0);
    }

    function test_disputeRejectsPendingAndReleased() public {
        uint256 id = _createFunded();
        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.PENDING
            )
        );
        escrow.raiseDispute(id, 1);

        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(payer);
        escrow.approveMilestone(id, 1);
        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.RELEASED
            )
        );
        escrow.raiseDispute(id, 1);
    }

    function test_resolverReleasePaysRecipientAndClearsDispute() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(payer);
        escrow.raiseDispute(id, 1);

        vm.prank(payer);
        vm.expectRevert(IMilestoneEscrow.NotResolver.selector);
        escrow.resolveDispute(id, 1, true);
        vm.prank(recipient);
        vm.expectRevert(IMilestoneEscrow.NotResolver.selector);
        escrow.resolveDispute(id, 1, true);

        vm.expectEmit(true, true, true, true, address(escrow));
        emit IMilestoneEscrow.DisputeResolved(id, 1, resolver, true, M1);
        vm.prank(resolver);
        escrow.resolveDispute(id, 1, true);

        assertEq(uint256(escrow.getMilestone(id, 1).status), uint256(IMilestoneEscrow.MilestoneStatus.RELEASED));
        assertEq(escrow.getMilestone(id, 1).approvedAt, 0);
        assertEq(token.balanceOf(recipient), M1);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.PARTIALLY_RELEASED));
        _assertBooks(id);

        vm.prank(resolver);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.RELEASED
            )
        );
        escrow.resolveDispute(id, 1, false);
        assertEq(token.balanceOf(recipient), M1);
    }

    function test_resolverRefundReturnsOnlyDisputedMilestone() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(payer);
        escrow.approveMilestone(id, 1);

        vm.prank(recipient);
        escrow.submitMilestone(id, 2);
        vm.prank(payer);
        escrow.raiseDispute(id, 2);

        uint256 payerBefore = token.balanceOf(payer);
        vm.prank(resolver);
        escrow.resolveDispute(id, 2, false);

        assertEq(token.balanceOf(payer), payerBefore + M2);
        assertEq(token.balanceOf(recipient), M1, "released milestone stays with recipient");
        assertEq(escrow.getEscrow(id).totalReleased, M1);
        assertEq(escrow.getEscrow(id).totalRefunded, M2);
        assertEq(escrow.remainingBalance(id), M3);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.PARTIALLY_RELEASED));
        _assertBooks(id);
    }

    function test_otherMilestonesContinueDuringADispute() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 2);
        vm.prank(payer);
        escrow.raiseDispute(id, 2);

        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(payer);
        escrow.approveMilestone(id, 1);

        assertEq(token.balanceOf(recipient), M1);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.DISPUTED));
        assertEq(uint256(escrow.getMilestone(id, 2).status), uint256(IMilestoneEscrow.MilestoneStatus.DISPUTED));
    }

    function test_refundUnsubmittedOnlyAfterDeadline() public {
        uint256 id = _createFunded();
        vm.prank(outsider);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.DeadlineNotReached.selector, deadline));
        escrow.refundUnsubmitted(id, 3);

        vm.warp(deadline);
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.DeadlineNotReached.selector, deadline));
        escrow.refundUnsubmitted(id, 3);

        vm.warp(deadline + 1);
        uint256 payerBefore = token.balanceOf(payer);
        vm.expectEmit(true, true, true, true, address(escrow));
        emit IMilestoneEscrow.RefundIssued(id, 3, payer, M3, IMilestoneEscrow.RefundReason.DEADLINE);
        vm.prank(outsider);
        escrow.refundUnsubmitted(id, 3);

        assertEq(token.balanceOf(payer), payerBefore + M3);
        assertEq(uint256(escrow.getMilestone(id, 3).status), uint256(IMilestoneEscrow.MilestoneStatus.REFUNDED));
        assertEq(escrow.remainingBalance(id), TOTAL - M3);
        _assertBooks(id);

        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.REFUNDED
            )
        );
        escrow.refundUnsubmitted(id, 3);
    }

    function test_refundRejectsSubmittedAndReleased() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.warp(deadline + 1);

        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.SUBMITTED
            )
        );
        escrow.refundUnsubmitted(id, 1);

        vm.prank(payer);
        escrow.approveMilestone(id, 1);
        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.RELEASED
            )
        );
        escrow.refundUnsubmitted(id, 1);
        assertEq(token.balanceOf(recipient), M1);
    }

    function test_partialReleaseThenRefundRemaining() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(payer);
        escrow.approveMilestone(id, 1);

        vm.warp(deadline + 1);
        vm.prank(payer);
        escrow.refundUnsubmitted(id, 2);
        vm.prank(payer);
        escrow.refundUnsubmitted(id, 3);

        IMilestoneEscrow.EscrowView memory v = escrow.getEscrow(id);
        assertEq(uint256(v.status), uint256(IMilestoneEscrow.EscrowStatus.COMPLETED));
        assertEq(v.totalDeposited, TOTAL);
        assertEq(v.totalReleased, M1);
        assertEq(v.totalRefunded, M2 + M3);
        assertEq(v.remaining, 0);
        assertEq(token.balanceOf(address(escrow)), 0);
        assertEq(token.balanceOf(recipient), M1);
        _assertBooks(id);
    }

    function test_waiverRefundsBeforeDeadlineAndOnlyRecipient() public {
        uint256 id = _createFunded();
        vm.prank(payer);
        vm.expectRevert(IMilestoneEscrow.NotRecipient.selector);
        escrow.waiveMilestone(id, 2);

        uint256 payerBefore = token.balanceOf(payer);
        vm.expectEmit(true, true, true, true, address(escrow));
        emit IMilestoneEscrow.RefundIssued(id, 2, payer, M2, IMilestoneEscrow.RefundReason.WAIVER);
        vm.prank(recipient);
        escrow.waiveMilestone(id, 2);

        assertEq(token.balanceOf(payer), payerBefore + M2);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.ACTIVE));
        _assertBooks(id);
    }

    function test_fullRefundEndsRefundedNotCancelled() public {
        uint256 id = _createFunded();
        uint256 payerBefore = token.balanceOf(payer);

        vm.prank(recipient);
        escrow.waiveMilestone(id, 1);
        vm.prank(recipient);
        escrow.waiveMilestone(id, 2);
        vm.prank(recipient);
        escrow.waiveMilestone(id, 3);

        IMilestoneEscrow.EscrowView memory v = escrow.getEscrow(id);
        assertEq(uint256(v.status), uint256(IMilestoneEscrow.EscrowStatus.REFUNDED));
        assertEq(v.totalReleased, 0);
        assertEq(v.totalRefunded, TOTAL);
        assertEq(v.remaining, 0);
        assertEq(token.balanceOf(payer), payerBefore + TOTAL);
        assertEq(token.balanceOf(recipient), 0);
        assertEq(token.balanceOf(address(escrow)), 0);

        vm.prank(recipient);
        vm.expectRevert(
            abi.encodeWithSelector(IMilestoneEscrow.InvalidState.selector, IMilestoneEscrow.EscrowStatus.REFUNDED)
        );
        escrow.waiveMilestone(id, 1);
    }

    function test_resolveRefundOfLastOpenMilestoneCompletesWhenSomethingWasReleased() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(payer);
        escrow.approveMilestone(id, 1);
        vm.prank(recipient);
        escrow.waiveMilestone(id, 3);

        vm.prank(recipient);
        escrow.submitMilestone(id, 2);
        vm.prank(payer);
        escrow.raiseDispute(id, 2);

        vm.prank(resolver);
        escrow.resolveDispute(id, 2, false);

        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.COMPLETED));
        assertEq(escrow.remainingBalance(id), 0);
        _assertBooks(id);
    }

    function testFuzz_refundCannotTouchReleasedAmount(uint96 rawReleased, uint96 rawRest) public {
        uint256 releasedAmt = bound(uint256(rawReleased), 1, 100_000e6);
        uint256 restAmt = bound(uint256(rawRest), 1, 100_000e6);
        string[] memory descriptions = new string[](2);
        uint256[] memory amounts = new uint256[](2);
        descriptions[0] = "done";
        descriptions[1] = "open";
        amounts[0] = releasedAmt;
        amounts[1] = restAmt;
        uint256 sum = releasedAmt + restAmt;

        vm.prank(payer);
        uint256 id =
            escrow.createEscrow(recipient, resolver, address(token), sum, deadline, reviewPeriod, descriptions, amounts);
        vm.prank(payer);
        escrow.fund(id);
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(payer);
        escrow.approveMilestone(id, 1);

        vm.warp(deadline + 1);
        vm.prank(payer);
        escrow.refundUnsubmitted(id, 2);

        assertEq(token.balanceOf(recipient), releasedAmt);
        assertEq(escrow.getEscrow(id).totalReleased, releasedAmt);
        assertEq(escrow.getEscrow(id).totalRefunded, restAmt);
        assertEq(escrow.remainingBalance(id), 0);
        assertEq(token.balanceOf(address(escrow)), 0);
    }
}
