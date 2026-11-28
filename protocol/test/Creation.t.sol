// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IMilestoneEscrow } from "../src/interfaces/IMilestoneEscrow.sol";
import { MilestoneEscrow } from "../src/MilestoneEscrow.sol";
import { EscrowTestBase } from "./Base.t.sol";

contract CreationTest is EscrowTestBase {
    function test_createStoresParticipantsMilestonesAndTotals() public {
        uint256 payerBefore = token.balanceOf(payer);
        uint256 id = _create();

        assertEq(id, 1);
        assertEq(escrow.escrowCount(), 1);
        assertEq(token.balanceOf(payer), payerBefore, "create must not pull tokens");

        IMilestoneEscrow.EscrowView memory v = escrow.getEscrow(id);
        assertEq(v.payer, payer);
        assertEq(v.recipient, recipient);
        assertEq(v.resolver, resolver);
        assertEq(v.token, address(token));
        assertEq(v.totalAmount, TOTAL);
        assertEq(v.totalDeposited, 0);
        assertEq(v.totalReleased, 0);
        assertEq(v.totalRefunded, 0);
        assertEq(v.remaining, 0);
        assertEq(v.deadline, deadline);
        assertEq(v.reviewPeriod, reviewPeriod);
        assertEq(uint256(v.status), uint256(IMilestoneEscrow.EscrowStatus.CREATED));
        assertEq(v.milestoneCount, 3);

        IMilestoneEscrow.Milestone memory first = escrow.getMilestone(id, 1);
        assertEq(first.id, 1);
        assertEq(first.description, "Discovery");
        assertEq(first.amount, M1);
        assertEq(uint256(first.status), uint256(IMilestoneEscrow.MilestoneStatus.PENDING));
        assertEq(first.submittedAt, 0);
        assertEq(first.approvedAt, 0);
        assertEq(escrow.getMilestone(id, 2).amount, M2);
        assertEq(escrow.getMilestone(id, 3).amount, M3);
    }

    function test_createEmitsEscrowCreated() public {
        (string[] memory descriptions, uint256[] memory amounts) = _threeMilestones();
        vm.expectEmit(true, true, true, true, address(escrow));
        emit IMilestoneEscrow.EscrowCreated(
            1, payer, recipient, resolver, address(token), TOTAL, deadline, reviewPeriod, 3
        );
        vm.prank(payer);
        escrow.createEscrow(recipient, resolver, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);
    }

    function test_createRejectsZeroAddresses() public {
        (string[] memory descriptions, uint256[] memory amounts) = _threeMilestones();
        vm.startPrank(payer);
        vm.expectRevert(IMilestoneEscrow.ZeroAddress.selector);
        escrow.createEscrow(address(0), resolver, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);
        vm.expectRevert(IMilestoneEscrow.ZeroAddress.selector);
        escrow.createEscrow(recipient, address(0), address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);
        vm.expectRevert(IMilestoneEscrow.ZeroAddress.selector);
        escrow.createEscrow(recipient, resolver, address(0), TOTAL, deadline, reviewPeriod, descriptions, amounts);
        vm.stopPrank();
    }

    function test_createRejectsRoleCollisions() public {
        (string[] memory descriptions, uint256[] memory amounts) = _threeMilestones();
        vm.startPrank(payer);
        vm.expectRevert(IMilestoneEscrow.InvalidRecipient.selector);
        escrow.createEscrow(payer, resolver, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);
        vm.expectRevert(IMilestoneEscrow.InvalidResolver.selector);
        escrow.createEscrow(recipient, payer, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);
        vm.expectRevert(IMilestoneEscrow.InvalidResolver.selector);
        escrow.createEscrow(recipient, recipient, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);
        vm.stopPrank();
    }

    function test_createRejectsEoaToken() public {
        (string[] memory descriptions, uint256[] memory amounts) = _threeMilestones();
        vm.prank(payer);
        vm.expectRevert(IMilestoneEscrow.InvalidToken.selector);
        escrow.createEscrow(recipient, resolver, outsider, TOTAL, deadline, reviewPeriod, descriptions, amounts);
    }

    function test_createRejectsZeroTotal() public {
        string[] memory descriptions = new string[](1);
        uint256[] memory amounts = new uint256[](1);
        descriptions[0] = "Only";
        amounts[0] = 0;
        vm.prank(payer);
        vm.expectRevert(IMilestoneEscrow.ZeroAmount.selector);
        escrow.createEscrow(recipient, resolver, address(token), 0, deadline, reviewPeriod, descriptions, amounts);
    }

    function test_createRejectsEmptyMilestoneList() public {
        string[] memory descriptions = new string[](0);
        uint256[] memory amounts = new uint256[](0);
        vm.prank(payer);
        vm.expectRevert(IMilestoneEscrow.NoMilestones.selector);
        escrow.createEscrow(recipient, resolver, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);
    }

    function test_createRejectsLengthMismatch() public {
        string[] memory descriptions = new string[](1);
        uint256[] memory amounts = new uint256[](2);
        descriptions[0] = "Only";
        amounts[0] = 1;
        amounts[1] = 1;
        vm.prank(payer);
        vm.expectRevert(IMilestoneEscrow.LengthMismatch.selector);
        escrow.createEscrow(recipient, resolver, address(token), 2, deadline, reviewPeriod, descriptions, amounts);
    }

    function test_createRejectsTooManyMilestones() public {
        uint256 n = escrow.MAX_MILESTONES() + 1;
        string[] memory descriptions = new string[](n);
        uint256[] memory amounts = new uint256[](n);
        for (uint256 i; i < n; ++i) {
            descriptions[i] = "m";
            amounts[i] = 1;
        }
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.TooManyMilestones.selector, n, escrow.MAX_MILESTONES()));
        escrow.createEscrow(recipient, resolver, address(token), n, deadline, reviewPeriod, descriptions, amounts);
    }

    function test_createAcceptsMaxMilestoneCount() public {
        uint256 n = escrow.MAX_MILESTONES();
        string[] memory descriptions = new string[](n);
        uint256[] memory amounts = new uint256[](n);
        for (uint256 i; i < n; ++i) {
            descriptions[i] = "m";
            amounts[i] = 1;
        }
        vm.prank(payer);
        uint256 id =
            escrow.createEscrow(recipient, resolver, address(token), n, deadline, reviewPeriod, descriptions, amounts);
        assertEq(escrow.milestoneCount(id), n);
        assertEq(escrow.getMilestone(id, n).id, n);
    }

    function test_createRejectsZeroMilestoneAmount() public {
        (string[] memory descriptions, uint256[] memory amounts) = _threeMilestones();
        amounts[1] = 0;
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.ZeroMilestoneAmount.selector, 1));
        escrow.createEscrow(recipient, resolver, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);
    }

    function test_createRejectsTotalMismatch() public {
        (string[] memory descriptions, uint256[] memory amounts) = _threeMilestones();
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.TotalMismatch.selector, TOTAL - 1, TOTAL));
        escrow.createEscrow(
            recipient, resolver, address(token), TOTAL - 1, deadline, reviewPeriod, descriptions, amounts
        );
    }

    function testFuzz_createRejectsAnyTotalMismatch(uint96 a, uint96 b, uint8 extra) public {
        uint256 first = bound(uint256(a), 1, 1e24);
        uint256 second = bound(uint256(b), 1, 1e24);
        uint256 bump = bound(uint256(extra), 1, 1000);
        string[] memory descriptions = new string[](2);
        uint256[] memory amounts = new uint256[](2);
        descriptions[0] = "a";
        descriptions[1] = "b";
        amounts[0] = first;
        amounts[1] = second;
        uint256 declared = first + second + bump;
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.TotalMismatch.selector, declared, first + second));
        escrow.createEscrow(
            recipient, resolver, address(token), declared, deadline, reviewPeriod, descriptions, amounts
        );
    }

    function test_createRejectsEmptyAndOversizedDescriptions() public {
        (string[] memory descriptions, uint256[] memory amounts) = _threeMilestones();
        descriptions[0] = "";
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.EmptyDescription.selector, 0));
        escrow.createEscrow(recipient, resolver, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);

        descriptions[0] = "Discovery";
        descriptions[2] = _long(escrow.MAX_DESCRIPTION_BYTES() + 1);
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.DescriptionTooLong.selector, 2));
        escrow.createEscrow(recipient, resolver, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts);
    }

    function test_createRejectsBadTiming() public {
        (string[] memory descriptions, uint256[] memory amounts) = _threeMilestones();
        vm.startPrank(payer);

        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.DeadlineNotFuture.selector, uint64(block.timestamp)));
        escrow.createEscrow(
            recipient,
            resolver,
            address(token),
            TOTAL,
            uint64(block.timestamp),
            reviewPeriod,
            descriptions,
            amounts
        );

        uint64 far = uint64(block.timestamp + escrow.MAX_DEADLINE_WINDOW() + 1);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.DeadlineTooFar.selector, far));
        escrow.createEscrow(recipient, resolver, address(token), TOTAL, far, reviewPeriod, descriptions, amounts);

        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.InvalidReviewPeriod.selector, uint64(0)));
        escrow.createEscrow(recipient, resolver, address(token), TOTAL, deadline, 0, descriptions, amounts);

        uint64 hugeReview = escrow.MAX_REVIEW_PERIOD() + 1;
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.InvalidReviewPeriod.selector, hugeReview));
        escrow.createEscrow(recipient, resolver, address(token), TOTAL, deadline, hugeReview, descriptions, amounts);
        vm.stopPrank();
    }

    function test_unknownIdsRevert() public {
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.EscrowNotFound.selector, 0));
        escrow.getEscrow(0);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.EscrowNotFound.selector, 9));
        escrow.remainingBalance(9);

        uint256 id = _create();
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.MilestoneNotFound.selector, id, 0));
        escrow.getMilestone(id, 0);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.MilestoneNotFound.selector, id, 4));
        escrow.getMilestone(id, 4);
    }

    function _long(uint256 n) internal pure returns (string memory out) {
        bytes memory raw = new bytes(n);
        for (uint256 i; i < n; ++i) {
            raw[i] = "a";
        }
        out = string(raw);
    }
}
