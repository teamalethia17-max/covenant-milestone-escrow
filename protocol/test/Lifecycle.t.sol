// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IMilestoneEscrow } from "../src/interfaces/IMilestoneEscrow.sol";
import { MockERC20 } from "../src/mocks/MockERC20.sol";
import { MilestoneEscrow } from "../src/MilestoneEscrow.sol";
import { EscrowTestBase } from "./Base.t.sol";

contract LifecycleTest is EscrowTestBase {
    function test_fundPullsExactAmountAndActivates() public {
        uint256 id = _create();
        uint256 beforePayer = token.balanceOf(payer);

        vm.expectEmit(true, true, false, true, address(escrow));
        emit IMilestoneEscrow.EscrowFunded(id, payer, TOTAL);
        vm.prank(payer);
        escrow.fund(id);

        IMilestoneEscrow.EscrowView memory v = escrow.getEscrow(id);
        assertEq(uint256(v.status), uint256(IMilestoneEscrow.EscrowStatus.ACTIVE));
        assertEq(v.totalDeposited, TOTAL);
        assertEq(v.remaining, TOTAL);
        assertEq(token.balanceOf(payer), beforePayer - TOTAL);
        assertEq(token.balanceOf(address(escrow)), TOTAL);
        _assertBooks(id);
    }

    function test_fundRejectsNonPayerDoubleFundAndCancelled() public {
        uint256 id = _create();

        vm.prank(recipient);
        vm.expectRevert(IMilestoneEscrow.NotPayer.selector);
        escrow.fund(id);

        vm.prank(payer);
        escrow.cancel(id);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.CANCELLED));

        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(IMilestoneEscrow.InvalidState.selector, IMilestoneEscrow.EscrowStatus.CANCELLED)
        );
        escrow.fund(id);

        uint256 second = _create();
        vm.prank(payer);
        escrow.fund(second);
        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(IMilestoneEscrow.InvalidState.selector, IMilestoneEscrow.EscrowStatus.ACTIVE)
        );
        escrow.fund(second);
    }

    function test_cancelOnlyBeforeFundingAndOnlyByPayer() public {
        uint256 id = _create();
        vm.prank(outsider);
        vm.expectRevert(IMilestoneEscrow.NotPayer.selector);
        escrow.cancel(id);

        vm.expectEmit(true, false, false, true, address(escrow));
        emit IMilestoneEscrow.EscrowCancelled(id);
        vm.prank(payer);
        escrow.cancel(id);

        uint256 funded = _createFunded();
        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(IMilestoneEscrow.InvalidState.selector, IMilestoneEscrow.EscrowStatus.ACTIVE)
        );
        escrow.cancel(funded);
    }

    function test_submitRecordsTimestampAndRejectsBadCalls() public {
        uint256 id = _createFunded();

        vm.prank(payer);
        vm.expectRevert(IMilestoneEscrow.NotRecipient.selector);
        escrow.submitMilestone(id, 1);

        vm.prank(recipient);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.MilestoneNotFound.selector, id, 9));
        escrow.submitMilestone(id, 9);

        uint64 nowTs = uint64(block.timestamp);
        vm.expectEmit(true, true, true, true, address(escrow));
        emit IMilestoneEscrow.MilestoneSubmitted(id, 1, recipient, nowTs);
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);

        IMilestoneEscrow.Milestone memory m = escrow.getMilestone(id, 1);
        assertEq(uint256(m.status), uint256(IMilestoneEscrow.MilestoneStatus.SUBMITTED));
        assertEq(m.submittedAt, nowTs);

        vm.prank(recipient);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.SUBMITTED
            )
        );
        escrow.submitMilestone(id, 1);

        uint256 unfunded = _create();
        vm.prank(recipient);
        vm.expectRevert(
            abi.encodeWithSelector(IMilestoneEscrow.InvalidState.selector, IMilestoneEscrow.EscrowStatus.CREATED)
        );
        escrow.submitMilestone(unfunded, 1);
    }

    function test_submitRejectsAfterDeadline() public {
        uint256 id = _createFunded();
        vm.warp(deadline + 1);
        vm.prank(recipient);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.DeadlinePassed.selector, deadline));
        escrow.submitMilestone(id, 1);
    }

    function test_submitAllowedAtExactDeadline() public {
        uint256 id = _createFunded();
        vm.warp(deadline);
        vm.prank(recipient);
        escrow.submitMilestone(id, 2);
        assertEq(escrow.getMilestone(id, 2).submittedAt, deadline);
    }

    function test_approveReleasesOnlyThatMilestone() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);

        uint256 recipientBefore = token.balanceOf(recipient);
        uint256 escrowBefore = token.balanceOf(address(escrow));

        vm.expectEmit(true, true, true, true, address(escrow));
        emit IMilestoneEscrow.MilestoneApproved(id, 1, payer, uint64(block.timestamp));
        vm.expectEmit(true, true, true, true, address(escrow));
        emit IMilestoneEscrow.PaymentReleased(
            id, 1, recipient, M1, IMilestoneEscrow.ReleaseReason.APPROVAL
        );
        vm.prank(payer);
        escrow.approveMilestone(id, 1);

        IMilestoneEscrow.Milestone memory m = escrow.getMilestone(id, 1);
        assertEq(uint256(m.status), uint256(IMilestoneEscrow.MilestoneStatus.RELEASED));
        assertEq(m.approvedAt, uint64(block.timestamp));
        assertEq(uint256(escrow.getMilestone(id, 2).status), uint256(IMilestoneEscrow.MilestoneStatus.PENDING));

        IMilestoneEscrow.EscrowView memory v = escrow.getEscrow(id);
        assertEq(uint256(v.status), uint256(IMilestoneEscrow.EscrowStatus.PARTIALLY_RELEASED));
        assertEq(v.totalReleased, M1);
        assertEq(v.totalRefunded, 0);
        assertEq(v.remaining, TOTAL - M1);
        assertEq(token.balanceOf(recipient), recipientBefore + M1);
        assertEq(token.balanceOf(address(escrow)), escrowBefore - M1);
        _assertBooks(id);
    }

    function test_approveRejectsUnauthorizedPendingAndRepeat() public {
        uint256 id = _createFunded();

        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.PENDING
            )
        );
        escrow.approveMilestone(id, 1);

        vm.prank(recipient);
        escrow.submitMilestone(id, 1);

        vm.prank(recipient);
        vm.expectRevert(IMilestoneEscrow.NotPayer.selector);
        escrow.approveMilestone(id, 1);
        vm.prank(outsider);
        vm.expectRevert(IMilestoneEscrow.NotPayer.selector);
        escrow.approveMilestone(id, 1);

        vm.prank(payer);
        escrow.approveMilestone(id, 1);

        vm.prank(payer);
        vm.expectRevert(
            abi.encodeWithSelector(
                IMilestoneEscrow.InvalidMilestoneState.selector, IMilestoneEscrow.MilestoneStatus.RELEASED
            )
        );
        escrow.approveMilestone(id, 1);
        assertEq(token.balanceOf(recipient), M1);
    }

    function testFuzz_onlyPayerCanApprove(address caller) public {
        vm.assume(caller != payer);
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(caller);
        vm.expectRevert(IMilestoneEscrow.NotPayer.selector);
        escrow.approveMilestone(id, 1);
    }

    function testFuzz_approvedAmountIsExact(uint96 raw) public {
        uint256 amount = bound(uint256(raw), 1, 500_000e6);
        string[] memory descriptions = new string[](1);
        uint256[] memory amounts = new uint256[](1);
        descriptions[0] = "Single";
        amounts[0] = amount;

        vm.prank(payer);
        uint256 id = escrow.createEscrow(
            recipient, resolver, address(token), amount, deadline, reviewPeriod, descriptions, amounts
        );
        vm.prank(payer);
        escrow.fund(id);
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);

        uint256 recipientBefore = token.balanceOf(recipient);
        vm.prank(payer);
        escrow.approveMilestone(id, 1);

        assertEq(token.balanceOf(recipient), recipientBefore + amount);
        assertEq(token.balanceOf(address(escrow)), 0);
        assertEq(escrow.remainingBalance(id), 0);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.COMPLETED));
        _assertBooks(id);
    }

    function test_fullApprovalCompletesAndEmits() public {
        uint256 id = _createFunded();
        _submitAndApprove(id, 1);
        _submitAndApprove(id, 2);
        _submitAndApprove(id, 3);

        IMilestoneEscrow.EscrowView memory v = escrow.getEscrow(id);
        assertEq(uint256(v.status), uint256(IMilestoneEscrow.EscrowStatus.COMPLETED));
        assertEq(v.totalReleased, TOTAL);
        assertEq(v.remaining, 0);
        assertEq(token.balanceOf(recipient), TOTAL);
        assertEq(token.balanceOf(address(escrow)), 0);
        _assertBooks(id);
    }

    function test_reviewTimeoutReleasesWithoutApprovalTimestamp() public {
        uint256 id = _createFunded();
        vm.prank(recipient);
        escrow.submitMilestone(id, 2);

        uint256 readyAt = block.timestamp + reviewPeriod;
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.ReviewPeriodNotElapsed.selector, readyAt));
        vm.prank(outsider);
        escrow.claimAfterReviewTimeout(id, 2);

        vm.warp(block.timestamp + reviewPeriod);
        vm.expectEmit(true, true, true, true, address(escrow));
        emit IMilestoneEscrow.PaymentReleased(
            id, 2, recipient, M2, IMilestoneEscrow.ReleaseReason.REVIEW_TIMEOUT
        );
        vm.prank(outsider);
        escrow.claimAfterReviewTimeout(id, 2);

        IMilestoneEscrow.Milestone memory m = escrow.getMilestone(id, 2);
        assertEq(uint256(m.status), uint256(IMilestoneEscrow.MilestoneStatus.RELEASED));
        assertEq(m.approvedAt, 0, "timeout is not a payer approval");
        assertEq(token.balanceOf(recipient), M2);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.PARTIALLY_RELEASED));
    }

    function test_twoTokensDoNotShareAccounting() public {
        MockERC20 other = new MockERC20("Other", "OTH");
        other.mint(payer, 100e6);
        vm.prank(payer);
        other.approve(address(escrow), type(uint256).max);

        uint256 first = _createFunded();
        string[] memory descriptions = new string[](1);
        uint256[] memory amounts = new uint256[](1);
        descriptions[0] = "Other work";
        amounts[0] = 100e6;
        vm.prank(payer);
        uint256 second = escrow.createEscrow(
            recipient, resolver, address(other), 100e6, deadline, reviewPeriod, descriptions, amounts
        );
        vm.prank(payer);
        escrow.fund(second);

        vm.prank(recipient);
        escrow.submitMilestone(second, 1);
        vm.prank(payer);
        escrow.approveMilestone(second, 1);

        assertEq(escrow.remainingBalance(first), TOTAL);
        assertEq(token.balanceOf(address(escrow)), TOTAL);
        assertEq(other.balanceOf(address(escrow)), 0);
        assertEq(other.balanceOf(recipient), 100e6);
        assertEq(uint256(escrow.getEscrow(second).status), uint256(IMilestoneEscrow.EscrowStatus.COMPLETED));
    }

    function test_directDonationIsNotWithdrawable() public {
        uint256 id = _createFunded();
        vm.prank(payer);
        token.transfer(address(escrow), 5e6);

        assertEq(escrow.remainingBalance(id), TOTAL);
        assertEq(token.balanceOf(address(escrow)), TOTAL + 5e6);
        _assertBooks(id);
    }

    function test_noHiddenWithdrawalSurface() public {
        (bool ownerOk,) = address(escrow).staticcall(abi.encodeWithSignature("owner()"));
        assertFalse(ownerOk);
        (bool sweepOk,) = address(escrow).call(abi.encodeWithSignature("sweep(address)", address(token)));
        assertFalse(sweepOk);
        (bool withdrawOk,) =
            address(escrow).call(abi.encodeWithSignature("withdraw(address,uint256)", address(token), 1));
        assertFalse(withdrawOk);
    }

    function test_plainEthIsRejected() public {
        vm.deal(address(this), 1 ether);
        vm.expectRevert(IMilestoneEscrow.EthNotAccepted.selector);
        payable(address(escrow)).transfer(1 ether);
    }

    function _submitAndApprove(uint256 id, uint256 milestoneId) internal {
        vm.prank(recipient);
        escrow.submitMilestone(id, milestoneId);
        vm.prank(payer);
        escrow.approveMilestone(id, milestoneId);
    }
}
