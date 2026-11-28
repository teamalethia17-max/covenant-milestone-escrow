// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title IMilestoneEscrow
/// @notice External interface for the non-custodial milestone escrow.
/// @dev This prototype is educational. It is not audited and must not hold real funds.
interface IMilestoneEscrow {
    /// @notice Sentinel plus lifecycle states. `NONE` is the zero value for unknown ids.
    enum EscrowStatus {
        NONE,
        CREATED,
        ACTIVE,
        PARTIALLY_RELEASED,
        COMPLETED,
        DISPUTED,
        CANCELLED,
        REFUNDED
    }

    enum MilestoneStatus {
        PENDING,
        SUBMITTED,
        RELEASED,
        DISPUTED,
        REFUNDED
    }

    /// @notice Why a milestone's allocation was returned to the payer.
    enum RefundReason {
        DEADLINE,
        WAIVER,
        DISPUTE
    }

    /// @notice Why a milestone's allocation was paid to the recipient.
    enum ReleaseReason {
        APPROVAL,
        REVIEW_TIMEOUT,
        DISPUTE
    }

    struct Milestone {
        uint256 id;
        string description;
        uint256 amount;
        MilestoneStatus status;
        uint64 submittedAt;
        uint64 approvedAt;
    }

    struct EscrowView {
        address payer;
        address recipient;
        address resolver;
        address token;
        uint256 totalAmount;
        uint256 totalDeposited;
        uint256 totalReleased;
        uint256 totalRefunded;
        uint256 remaining;
        uint64 deadline;
        uint64 reviewPeriod;
        EscrowStatus status;
        uint256 milestoneCount;
    }

    event EscrowCreated(
        uint256 indexed escrowId,
        address indexed payer,
        address indexed recipient,
        address resolver,
        address token,
        uint256 totalAmount,
        uint64 deadline,
        uint64 reviewPeriod,
        uint256 milestoneCount
    );
    event EscrowFunded(uint256 indexed escrowId, address indexed payer, uint256 amount);
    event EscrowCancelled(uint256 indexed escrowId);
    event EscrowCompleted(uint256 indexed escrowId);
    event EscrowRefunded(uint256 indexed escrowId);
    event MilestoneSubmitted(
        uint256 indexed escrowId, uint256 indexed milestoneId, address indexed recipient, uint64 submittedAt
    );
    event MilestoneApproved(
        uint256 indexed escrowId, uint256 indexed milestoneId, address indexed payer, uint64 approvedAt
    );
    event PaymentReleased(
        uint256 indexed escrowId,
        uint256 indexed milestoneId,
        address indexed recipient,
        uint256 amount,
        ReleaseReason reason
    );
    event DisputeRaised(uint256 indexed escrowId, uint256 indexed milestoneId, address indexed raisedBy);
    event DisputeResolved(
        uint256 indexed escrowId,
        uint256 indexed milestoneId,
        address indexed resolver,
        bool releaseToRecipient,
        uint256 amount
    );
    event RefundIssued(
        uint256 indexed escrowId,
        uint256 indexed milestoneId,
        address indexed payer,
        uint256 amount,
        RefundReason reason
    );

    error ZeroAddress();
    error InvalidRecipient();
    error InvalidResolver();
    error InvalidToken();
    error ZeroAmount();
    error NoMilestones();
    error LengthMismatch();
    error TooManyMilestones(uint256 count, uint256 max);
    error ZeroMilestoneAmount(uint256 index);
    error EmptyDescription(uint256 index);
    error DescriptionTooLong(uint256 index);
    error TotalMismatch(uint256 declared, uint256 actual);
    error DeadlineNotFuture(uint64 deadline);
    error DeadlineTooFar(uint64 deadline);
    error InvalidReviewPeriod(uint64 reviewPeriod);
    error EscrowNotFound(uint256 escrowId);
    error MilestoneNotFound(uint256 escrowId, uint256 milestoneId);
    error InvalidState(EscrowStatus status);
    error InvalidMilestoneState(MilestoneStatus status);
    error NotPayer();
    error NotRecipient();
    error NotParty();
    error NotResolver();
    error DeadlinePassed(uint64 deadline);
    error DeadlineNotReached(uint64 deadline);
    error ReviewPeriodNotElapsed(uint256 readyAt);
    error UnexpectedBalanceChange(uint256 expected, uint256 actual);
    error AccountingInvariant();
    error EthNotAccepted();

    function escrowCount() external view returns (uint256);

    function createEscrow(
        address recipient,
        address resolver,
        address token,
        uint256 totalAmount,
        uint64 deadline,
        uint64 reviewPeriod,
        string[] calldata descriptions,
        uint256[] calldata amounts
    ) external returns (uint256 escrowId);

    function fund(uint256 escrowId) external;

    function cancel(uint256 escrowId) external;

    function submitMilestone(uint256 escrowId, uint256 milestoneId) external;

    function approveMilestone(uint256 escrowId, uint256 milestoneId) external;

    function claimAfterReviewTimeout(uint256 escrowId, uint256 milestoneId) external;

    function raiseDispute(uint256 escrowId, uint256 milestoneId) external;

    function resolveDispute(uint256 escrowId, uint256 milestoneId, bool releaseToRecipient) external;

    function refundUnsubmitted(uint256 escrowId, uint256 milestoneId) external;

    function waiveMilestone(uint256 escrowId, uint256 milestoneId) external;

    function getEscrow(uint256 escrowId) external view returns (EscrowView memory);

    function getMilestone(uint256 escrowId, uint256 milestoneId) external view returns (Milestone memory);

    function milestoneCount(uint256 escrowId) external view returns (uint256);

    function remainingBalance(uint256 escrowId) external view returns (uint256);
}
