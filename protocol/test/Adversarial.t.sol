// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { SafeERC20 } from "openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import { IMilestoneEscrow } from "../src/interfaces/IMilestoneEscrow.sol";
import { MilestoneEscrow } from "../src/MilestoneEscrow.sol";
import { FalseReturnERC20, FeeOnTransferERC20, NoReturnERC20, ReenteringERC20 } from "./mocks/AdversarialTokens.sol";
import { EscrowTestBase } from "./Base.t.sol";

contract AdversarialTest is EscrowTestBase {
    function test_falseReturnTokenCannotFund() public {
        FalseReturnERC20 bad = new FalseReturnERC20();
        uint256 id = _createWith(address(bad), 100);
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(SafeERC20.SafeERC20FailedOperation.selector, address(bad)));
        escrow.fund(id);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.CREATED));
        assertEq(escrow.getEscrow(id).totalDeposited, 0);
    }

    function test_feeOnTransferDepositRevertsAndLeavesStatusCreated() public {
        FeeOnTransferERC20 fee = new FeeOnTransferERC20();
        uint256 amount = 1_000e6;
        fee.mint(payer, amount);
        vm.prank(payer);
        fee.approve(address(escrow), amount);

        uint256 id = _createWith(address(fee), amount);
        uint256 payerBefore = fee.balanceOf(payer);

        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(IMilestoneEscrow.UnexpectedBalanceChange.selector, amount, amount - amount / 10));
        escrow.fund(id);

        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.CREATED));
        assertEq(fee.balanceOf(payer), payerBefore);
        assertEq(fee.balanceOf(address(escrow)), 0);
    }

    function test_noReturnDataTokenStillSettlesExactly() public {
        NoReturnERC20 silent = new NoReturnERC20();
        uint256 amount = 80e6;
        silent.mint(payer, amount);
        vm.prank(payer);
        silent.approve(address(escrow), amount);

        uint256 id = _createWith(address(silent), amount);
        vm.prank(payer);
        escrow.fund(id);
        vm.prank(recipient);
        escrow.submitMilestone(id, 1);
        vm.prank(payer);
        escrow.approveMilestone(id, 1);

        assertEq(silent.balanceOf(recipient), amount);
        assertEq(silent.balanceOf(address(escrow)), 0);
        assertEq(escrow.remainingBalance(id), 0);
        assertEq(uint256(escrow.getEscrow(id).status), uint256(IMilestoneEscrow.EscrowStatus.COMPLETED));
    }

    function test_reenteringApproveCannotDoubleRelease() public {
        (MilestoneEscrow box, ReenteringERC20 bad, uint256 id) = _reenteringEscrow(ReenteringERC20.Mode.APPROVE);
        bad.arm();

        vm.prank(payer);
        escrowApprove(box, id);

        assertEq(bad.attempts(), 1);
        assertEq(bad.balanceOf(recipient), 100e6);
        assertEq(bad.balanceOf(address(box)), 200e6, "sibling tranches stay in the contract");
        assertEq(box.getEscrow(id).totalReleased, 100e6);
        assertEq(uint256(box.getMilestone(id, 1).status), uint256(IMilestoneEscrow.MilestoneStatus.RELEASED));
        assertEq(uint256(box.getMilestone(id, 2).status), uint256(IMilestoneEscrow.MilestoneStatus.PENDING));
    }

    function test_reenteringFundCannotDoublePull() public {
        (MilestoneEscrow box, ReenteringERC20 bad, uint256 fresh) = _createdOnly(ReenteringERC20.Mode.FUND);
        bad.arm();
        uint256 payerBefore = bad.balanceOf(payer);

        vm.prank(payer);
        box.fund(fresh);

        assertEq(bad.attempts(), 1);
        assertEq(bad.balanceOf(address(box)), 300e6);
        assertEq(bad.balanceOf(payer), payerBefore - 300e6);
        assertEq(box.getEscrow(fresh).totalDeposited, 300e6);
        assertEq(uint256(box.getEscrow(fresh).status), uint256(IMilestoneEscrow.EscrowStatus.ACTIVE));
    }

    function test_releaseCallbackCannotWaiveSiblingMilestone() public {
        (MilestoneEscrow box, ReenteringERC20 bad, uint256 id) = _reenteringEscrow(ReenteringERC20.Mode.WAIVE);
        bad.arm();
        uint256 payerBefore = bad.balanceOf(payer);

        vm.prank(payer);
        box.approveMilestone(id, 1);

        assertEq(bad.attempts(), 1);
        assertEq(bad.balanceOf(recipient), 100e6);
        assertEq(bad.balanceOf(payer), payerBefore, "waive during release must not refund");
        assertEq(uint256(box.getMilestone(id, 2).status), uint256(IMilestoneEscrow.MilestoneStatus.PENDING));
        assertEq(box.remainingBalance(id), 200e6);
    }

    function _createWith(address token_, uint256 amount) internal returns (uint256 id) {
        string[] memory descriptions = new string[](1);
        uint256[] memory amounts = new uint256[](1);
        descriptions[0] = "Work";
        amounts[0] = amount;
        vm.prank(payer);
        id = escrow.createEscrow(recipient, resolver, token_, amount, deadline, reviewPeriod, descriptions, amounts);
    }

    function _reenteringEscrow(ReenteringERC20.Mode mode)
        internal
        returns (MilestoneEscrow box, ReenteringERC20 bad, uint256 id)
    {
        bad = new ReenteringERC20();
        box = new MilestoneEscrow();
        bad.mint(payer, 1_000_000e6);
        vm.prank(payer);
        bad.approve(address(box), type(uint256).max);

        string[] memory descriptions = new string[](3);
        uint256[] memory amounts = new uint256[](3);
        descriptions[0] = "One";
        descriptions[1] = "Two";
        descriptions[2] = "Three";
        amounts[0] = 100e6;
        amounts[1] = 100e6;
        amounts[2] = 100e6;

        vm.prank(payer);
        id = box.createEscrow(recipient, resolver, address(bad), 300e6, deadline, reviewPeriod, descriptions, amounts);
        bad.configure(box, id, 1, mode);
        vm.prank(payer);
        box.fund(id);
        vm.prank(recipient);
        box.submitMilestone(id, 1);
    }

    function _createdOnly(ReenteringERC20.Mode mode)
        internal
        returns (MilestoneEscrow box, ReenteringERC20 bad, uint256 id)
    {
        bad = new ReenteringERC20();
        box = new MilestoneEscrow();
        bad.mint(payer, 1_000_000e6);
        vm.prank(payer);
        bad.approve(address(box), type(uint256).max);

        string[] memory descriptions = new string[](3);
        uint256[] memory amounts = new uint256[](3);
        descriptions[0] = "One";
        descriptions[1] = "Two";
        descriptions[2] = "Three";
        amounts[0] = 100e6;
        amounts[1] = 100e6;
        amounts[2] = 100e6;

        vm.prank(payer);
        id = box.createEscrow(recipient, resolver, address(bad), 300e6, deadline, reviewPeriod, descriptions, amounts);
        bad.configure(box, id, 1, mode);
    }

    function escrowApprove(MilestoneEscrow box, uint256 id) internal {
        box.approveMilestone(id, 1);
    }
}
