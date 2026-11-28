// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { IMilestoneEscrow } from "../src/interfaces/IMilestoneEscrow.sol";
import { EscrowHandler } from "./handlers/EscrowHandler.sol";

/// @notice Accounting and status invariants over random milestone sequences.
contract MilestoneEscrowInvariantTest is Test {
    EscrowHandler internal handler;

    function setUp() public {
        handler = new EscrowHandler();
        targetContract(address(handler));
        excludeContract(address(this));

        bytes4[] memory selectors = new bytes4[](9);
        selectors[0] = handler.fundNew.selector;
        selectors[1] = handler.warp.selector;
        selectors[2] = handler.submit.selector;
        selectors[3] = handler.approve.selector;
        selectors[4] = handler.claim.selector;
        selectors[5] = handler.dispute.selector;
        selectors[6] = handler.resolve.selector;
        selectors[7] = handler.refund.selector;
        selectors[8] = handler.waive.selector;
        targetSelector(FuzzSelector({ addr: address(handler), selectors: selectors }));
    }

    function test_handlerCanFund() public {
        handler.fundNew(1, 10, 10, uint32(3 days), uint32(1 days));
        assertEq(handler.escrow().escrowCount(), 1);
        assertGt(handler.ghostDeposited(), 0);
        assertEq(handler.token().balanceOf(address(handler.escrow())), handler.ghostDeposited());
    }

    function invariant_accountingMatchesGhostAndToken() public view {
        uint256 n = handler.escrow().escrowCount();
        uint256 deposited;
        uint256 released;
        uint256 refunded;
        uint256 remaining;

        for (uint256 id = 1; id <= n; ++id) {
            IMilestoneEscrow.EscrowView memory v = handler.escrow().getEscrow(id);
            assertEq(v.totalDeposited, v.totalReleased + v.totalRefunded + v.remaining);

            uint256 milestoneSum;
            uint256 releasedSum;
            uint256 refundedSum;
            for (uint256 mid = 1; mid <= v.milestoneCount; ++mid) {
                IMilestoneEscrow.Milestone memory m = handler.escrow().getMilestone(id, mid);
                milestoneSum += m.amount;
                if (m.status == IMilestoneEscrow.MilestoneStatus.RELEASED) releasedSum += m.amount;
                if (m.status == IMilestoneEscrow.MilestoneStatus.REFUNDED) refundedSum += m.amount;
            }
            assertEq(milestoneSum, v.totalAmount);
            assertEq(releasedSum, v.totalReleased);
            assertEq(refundedSum, v.totalRefunded);

            if (v.status == IMilestoneEscrow.EscrowStatus.CREATED || v.status == IMilestoneEscrow.EscrowStatus.CANCELLED)
            {
                assertEq(v.totalDeposited, 0);
            }
            if (v.status == IMilestoneEscrow.EscrowStatus.REFUNDED) {
                assertEq(v.remaining, 0);
                assertEq(v.totalReleased, 0);
                assertGt(v.totalDeposited, 0);
            }
            if (v.status == IMilestoneEscrow.EscrowStatus.COMPLETED) {
                assertEq(v.remaining, 0);
                assertGt(v.totalReleased, 0);
            }
            if (v.status == IMilestoneEscrow.EscrowStatus.ACTIVE) {
                assertEq(v.totalReleased, 0);
                assertGt(v.remaining, 0);
            }
            if (v.status == IMilestoneEscrow.EscrowStatus.PARTIALLY_RELEASED) {
                assertGt(v.totalReleased, 0);
                assertGt(v.remaining, 0);
            }

            deposited += v.totalDeposited;
            released += v.totalReleased;
            refunded += v.totalRefunded;
            remaining += v.remaining;
        }

        assertEq(deposited, handler.ghostDeposited());
        assertEq(released, handler.ghostReleased());
        assertEq(refunded, handler.ghostRefunded());
        assertEq(handler.token().balanceOf(address(handler.escrow())), remaining);
    }
}
