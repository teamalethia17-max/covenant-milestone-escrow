// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { IMilestoneEscrow } from "../src/interfaces/IMilestoneEscrow.sol";
import { MilestoneEscrow } from "../src/MilestoneEscrow.sol";
import { MockERC20 } from "../src/mocks/MockERC20.sol";

/// @notice Shared fixture for escrow tests. Tokens are test assets only.
abstract contract EscrowTestBase is Test {
    MilestoneEscrow internal escrow;
    MockERC20 internal token;

    address internal payer;
    address internal recipient;
    address internal resolver;
    address internal outsider;

    uint64 internal deadline;
    uint64 internal reviewPeriod;

    uint256 internal constant M1 = 4_000e6;
    uint256 internal constant M2 = 12_000e6;
    uint256 internal constant M3 = 6_000e6;
    uint256 internal constant TOTAL = M1 + M2 + M3;

    function setUp() public virtual {
        escrow = new MilestoneEscrow();
        token = new MockERC20("Mock Dollar", "mUSD");
        payer = makeAddr("payer");
        recipient = makeAddr("recipient");
        resolver = makeAddr("resolver");
        outsider = makeAddr("outsider");

        token.mint(payer, 1_000_000e6);
        vm.prank(payer);
        token.approve(address(escrow), type(uint256).max);

        deadline = uint64(block.timestamp + 30 days);
        reviewPeriod = 7 days;
    }

    function _threeMilestones() internal pure returns (string[] memory descriptions, uint256[] memory amounts) {
        descriptions = new string[](3);
        amounts = new uint256[](3);
        descriptions[0] = "Discovery";
        descriptions[1] = "Build";
        descriptions[2] = "Launch";
        amounts[0] = M1;
        amounts[1] = M2;
        amounts[2] = M3;
    }

    function _create() internal returns (uint256 id) {
        (string[] memory descriptions, uint256[] memory amounts) = _threeMilestones();
        vm.prank(payer);
        id = escrow.createEscrow(
            recipient, resolver, address(token), TOTAL, deadline, reviewPeriod, descriptions, amounts
        );
    }

    function _createFunded() internal returns (uint256 id) {
        id = _create();
        vm.prank(payer);
        escrow.fund(id);
    }

    function _assertBooks(uint256 id) internal view {
        IMilestoneEscrow.EscrowView memory v = escrow.getEscrow(id);
        assertEq(v.totalDeposited, v.totalReleased + v.totalRefunded + v.remaining);
        assertEq(escrow.remainingBalance(id), v.remaining);
    }
}
