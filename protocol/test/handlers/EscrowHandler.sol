// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { IMilestoneEscrow } from "../../src/interfaces/IMilestoneEscrow.sol";
import { MilestoneEscrow } from "../../src/MilestoneEscrow.sol";
import { MockERC20 } from "../../src/mocks/MockERC20.sol";

/// @notice Bounded actor used by the invariant suite. Invalid calls return
///         instead of reverting so the fuzzer can keep exploring.
contract EscrowHandler is Test {
    MilestoneEscrow public escrow;
    MockERC20 public token;
    address public payer;
    address public recipient;
    address public resolver;

    uint256 public ghostDeposited;
    uint256 public ghostReleased;
    uint256 public ghostRefunded;

    constructor() {
        escrow = new MilestoneEscrow();
        token = new MockERC20("Mock Dollar", "mUSD");
        payer = makeAddr("payer");
        recipient = makeAddr("recipient");
        resolver = makeAddr("resolver");
        token.mint(payer, type(uint96).max);
        vm.prank(payer);
        token.approve(address(escrow), type(uint256).max);
    }

    function fundNew(uint8 rawCount, uint96 rawA, uint96 rawB, uint32 rawDeadline, uint32 rawReview) external {
        if (escrow.escrowCount() >= 5) return;

        uint256 count = bound(uint256(rawCount), 1, 4);
        uint64 review = uint64(bound(uint256(rawReview), 1, 20 days));
        uint64 dl = uint64(block.timestamp + bound(uint256(rawDeadline), 1 hours, 120 days));

        string[] memory descriptions = new string[](count);
        uint256[] memory amounts = new uint256[](count);
        uint256 total;
        for (uint256 i; i < count; ++i) {
            descriptions[i] = "milestone";
            uint256 amount = bound(uint256(keccak256(abi.encode(rawA, rawB, i))), 1, 1e9);
            amounts[i] = amount;
            total += amount;
        }

        vm.prank(payer);
        uint256 id =
            escrow.createEscrow(recipient, resolver, address(token), total, dl, review, descriptions, amounts);
        vm.prank(payer);
        escrow.fund(id);
        ghostDeposited += total;
    }

    function warp(uint32 delta) external {
        vm.warp(block.timestamp + bound(uint256(delta), 0, 60 days));
    }

    function submit(uint256 rawId, uint256 rawIndex) external {
        (uint256 id, uint256 mid) = _pick(rawId, rawIndex);
        if (id == 0) return;
        vm.prank(recipient);
        try escrow.submitMilestone(id, mid) {} catch {}
    }

    function approve(uint256 rawId, uint256 rawIndex) external {
        (uint256 id, uint256 mid) = _pick(rawId, rawIndex);
        if (id == 0) return;
        IMilestoneEscrow.Milestone memory m = escrow.getMilestone(id, mid);
        vm.prank(payer);
        try escrow.approveMilestone(id, mid) {
            ghostReleased += m.amount;
        } catch {}
    }

    function claim(uint256 rawId, uint256 rawIndex) external {
        (uint256 id, uint256 mid) = _pick(rawId, rawIndex);
        if (id == 0) return;
        IMilestoneEscrow.Milestone memory m = escrow.getMilestone(id, mid);
        try escrow.claimAfterReviewTimeout(id, mid) {
            ghostReleased += m.amount;
        } catch {}
    }

    function dispute(uint256 rawId, uint256 rawIndex, uint8 who) external {
        (uint256 id, uint256 mid) = _pick(rawId, rawIndex);
        if (id == 0) return;
        vm.prank(who % 2 == 0 ? payer : recipient);
        try escrow.raiseDispute(id, mid) {} catch {}
    }

    function resolve(uint256 rawId, uint256 rawIndex, bool releaseToRecipient) external {
        (uint256 id, uint256 mid) = _pick(rawId, rawIndex);
        if (id == 0) return;
        IMilestoneEscrow.Milestone memory m = escrow.getMilestone(id, mid);
        vm.prank(resolver);
        try escrow.resolveDispute(id, mid, releaseToRecipient) {
            if (releaseToRecipient) ghostReleased += m.amount;
            else ghostRefunded += m.amount;
        } catch {}
    }

    function refund(uint256 rawId, uint256 rawIndex) external {
        (uint256 id, uint256 mid) = _pick(rawId, rawIndex);
        if (id == 0) return;
        IMilestoneEscrow.Milestone memory m = escrow.getMilestone(id, mid);
        try escrow.refundUnsubmitted(id, mid) {
            ghostRefunded += m.amount;
        } catch {}
    }

    function waive(uint256 rawId, uint256 rawIndex) external {
        (uint256 id, uint256 mid) = _pick(rawId, rawIndex);
        if (id == 0) return;
        IMilestoneEscrow.Milestone memory m = escrow.getMilestone(id, mid);
        vm.prank(recipient);
        try escrow.waiveMilestone(id, mid) {
            ghostRefunded += m.amount;
        } catch {}
    }

    function _pick(uint256 rawId, uint256 rawIndex) internal view returns (uint256 id, uint256 mid) {
        uint256 n = escrow.escrowCount();
        if (n == 0) return (0, 0);
        id = bound(rawId, 1, n);
        uint256 count = escrow.milestoneCount(id);
        mid = bound(rawIndex, 1, count);
    }
}
