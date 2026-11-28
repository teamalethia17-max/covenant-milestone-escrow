// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { ReentrancyGuard } from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import { IERC20 } from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import { IMilestoneEscrow } from "./interfaces/IMilestoneEscrow.sol";

/// @title MilestoneEscrow
/// @author Covenant
/// @notice Non-custodial escrow that releases a mock ERC-20 by milestone.
///
/// The contract holds deposits. There is no owner, no upgrade admin, and no
/// function that lets an operator sweep balances. Each escrow names its own
/// payer, recipient, and resolver. The resolver can only decide a milestone
/// that is already disputed, and only by paying the recipient or refunding
/// the payer. Already-released funds cannot be recalled.
///
/// # Timing policy
/// - `deadline` is the last timestamp at which the recipient may submit a
///   pending milestone. One second later, any still-pending milestone may be
///   refunded to the payer by anyone (the destination is fixed).
/// - `reviewPeriod` starts when a milestone is submitted. The payer may
///   approve or dispute during that window. When it elapses, anyone may
///   release that milestone to the recipient. A dispute opened before the
///   window ends blocks the timeout release.
///
/// # Token assumptions
/// The token must deliver the exact `amount` on both `transferFrom` (deposit)
/// and `transfer` (release or refund). Fee-on-transfer, rebasing, and
/// callback tokens that cannot tolerate a revert are unsupported. Tokens are
/// pulled and pushed with OpenZeppelin `SafeERC20`. The balance is measured
/// around every transfer and the call reverts unless the delta matches.
///
/// This contract is an educational prototype. It is not audited and it is
/// not safe for real funds.
contract MilestoneEscrow is IMilestoneEscrow, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant MAX_MILESTONES = 32;
    uint256 public constant MAX_DESCRIPTION_BYTES = 256;
    uint64 public constant MAX_REVIEW_PERIOD = 366 days;
    uint64 public constant MAX_DEADLINE_WINDOW = 3660 days;

    /// @inheritdoc IMilestoneEscrow
    uint256 public override escrowCount;

    struct EscrowRecord {
        address payer;
        address recipient;
        address resolver;
        address token;
        uint256 totalAmount;
        uint256 totalDeposited;
        uint256 totalReleased;
        uint256 totalRefunded;
        uint64 deadline;
        uint64 reviewPeriod;
        EscrowStatus status;
        bool exists;
    }

    mapping(uint256 id => EscrowRecord) private _escrows;
    mapping(uint256 id => Milestone[]) private _milestones;

    /// @inheritdoc IMilestoneEscrow
    function createEscrow(
        address recipient,
        address resolver,
        address token,
        uint256 totalAmount,
        uint64 deadline,
        uint64 reviewPeriod,
        string[] calldata descriptions,
        uint256[] calldata amounts
    ) external override returns (uint256 escrowId) {
        if (recipient == address(0) || resolver == address(0) || token == address(0)) revert ZeroAddress();
        if (recipient == msg.sender) revert InvalidRecipient();
        if (resolver == msg.sender || resolver == recipient) revert InvalidResolver();
        if (token.code.length == 0) revert InvalidToken();
        if (totalAmount == 0) revert ZeroAmount();
        if (deadline <= block.timestamp) revert DeadlineNotFuture(deadline);
        if (deadline > block.timestamp + MAX_DEADLINE_WINDOW) revert DeadlineTooFar(deadline);
        if (reviewPeriod == 0 || reviewPeriod > MAX_REVIEW_PERIOD) revert InvalidReviewPeriod(reviewPeriod);

        uint256 count = descriptions.length;
        if (count == 0) revert NoMilestones();
        if (count != amounts.length) revert LengthMismatch();
        if (count > MAX_MILESTONES) revert TooManyMilestones(count, MAX_MILESTONES);

        uint256 sum;
        for (uint256 i; i < count; ++i) {
            if (amounts[i] == 0) revert ZeroMilestoneAmount(i);
            uint256 length = bytes(descriptions[i]).length;
            if (length == 0) revert EmptyDescription(i);
            if (length > MAX_DESCRIPTION_BYTES) revert DescriptionTooLong(i);
            sum += amounts[i];
        }
        if (sum != totalAmount) revert TotalMismatch(totalAmount, sum);

        escrowId = ++escrowCount;

        EscrowRecord storage created = _escrows[escrowId];
        created.payer = msg.sender;
        created.recipient = recipient;
        created.resolver = resolver;
        created.token = token;
        created.totalAmount = totalAmount;
        created.deadline = deadline;
        created.reviewPeriod = reviewPeriod;
        created.status = EscrowStatus.CREATED;
        created.exists = true;

        for (uint256 i; i < count; ++i) {
            _milestones[escrowId].push(
                Milestone({
                    id: i + 1,
                    description: descriptions[i],
                    amount: amounts[i],
                    status: MilestoneStatus.PENDING,
                    submittedAt: 0,
                    approvedAt: 0
                })
            );
        }

        emit EscrowCreated(
            escrowId, msg.sender, recipient, resolver, token, totalAmount, deadline, reviewPeriod, count
        );
    }

    /// @inheritdoc IMilestoneEscrow
    function fund(uint256 escrowId) external override nonReentrant {
        EscrowRecord storage e = _requireEscrow(escrowId);
        if (msg.sender != e.payer) revert NotPayer();
        if (e.status != EscrowStatus.CREATED) revert InvalidState(e.status);

        // Effects before the token interaction. A reentering caller observes
        // an already-funded escrow and cannot pass this gate twice.
        uint256 amount = e.totalAmount;
        e.totalDeposited = amount;
        e.status = EscrowStatus.ACTIVE;
        emit EscrowFunded(escrowId, msg.sender, amount);

        _pull(IERC20(e.token), msg.sender, amount);
    }

    /// @inheritdoc IMilestoneEscrow
    function cancel(uint256 escrowId) external override {
        EscrowRecord storage e = _requireEscrow(escrowId);
        if (msg.sender != e.payer) revert NotPayer();
        if (e.status != EscrowStatus.CREATED) revert InvalidState(e.status);
        e.status = EscrowStatus.CANCELLED;
        emit EscrowCancelled(escrowId);
    }

    /// @inheritdoc IMilestoneEscrow
    function submitMilestone(uint256 escrowId, uint256 milestoneId) external override {
        EscrowRecord storage e = _requireEscrow(escrowId);
        if (msg.sender != e.recipient) revert NotRecipient();
        _requireOperable(e);
        if (block.timestamp > e.deadline) revert DeadlinePassed(e.deadline);

        Milestone storage m = _milestone(escrowId, milestoneId);
        if (m.status != MilestoneStatus.PENDING) revert InvalidMilestoneState(m.status);

        m.status = MilestoneStatus.SUBMITTED;
        m.submittedAt = uint64(block.timestamp);
        emit MilestoneSubmitted(escrowId, milestoneId, msg.sender, m.submittedAt);
    }

    /// @inheritdoc IMilestoneEscrow
    function approveMilestone(uint256 escrowId, uint256 milestoneId) external override nonReentrant {
        EscrowRecord storage e = _requireEscrow(escrowId);
        if (msg.sender != e.payer) revert NotPayer();
        _requireOperable(e);

        Milestone storage m = _milestone(escrowId, milestoneId);
        if (m.status != MilestoneStatus.SUBMITTED) revert InvalidMilestoneState(m.status);

        m.approvedAt = uint64(block.timestamp);
        emit MilestoneApproved(escrowId, milestoneId, msg.sender, m.approvedAt);
        _release(e, m, escrowId, ReleaseReason.APPROVAL);
    }

    /// @inheritdoc IMilestoneEscrow
    function claimAfterReviewTimeout(uint256 escrowId, uint256 milestoneId) external override nonReentrant {
        EscrowRecord storage e = _requireEscrow(escrowId);
        _requireOperable(e);

        Milestone storage m = _milestone(escrowId, milestoneId);
        if (m.status != MilestoneStatus.SUBMITTED) revert InvalidMilestoneState(m.status);

        uint256 readyAt = uint256(m.submittedAt) + uint256(e.reviewPeriod);
        if (block.timestamp < readyAt) revert ReviewPeriodNotElapsed(readyAt);

        _release(e, m, escrowId, ReleaseReason.REVIEW_TIMEOUT);
    }

    /// @inheritdoc IMilestoneEscrow
    function raiseDispute(uint256 escrowId, uint256 milestoneId) external override {
        EscrowRecord storage e = _requireEscrow(escrowId);
        if (msg.sender != e.payer && msg.sender != e.recipient) revert NotParty();
        _requireOperable(e);

        Milestone storage m = _milestone(escrowId, milestoneId);
        if (m.status != MilestoneStatus.SUBMITTED) revert InvalidMilestoneState(m.status);

        m.status = MilestoneStatus.DISPUTED;
        emit DisputeRaised(escrowId, milestoneId, msg.sender);
        _refresh(e, escrowId);
    }

    /// @inheritdoc IMilestoneEscrow
    function resolveDispute(uint256 escrowId, uint256 milestoneId, bool releaseToRecipient)
        external
        override
        nonReentrant
    {
        EscrowRecord storage e = _requireEscrow(escrowId);
        if (msg.sender != e.resolver) revert NotResolver();
        _requireOperable(e);

        Milestone storage m = _milestone(escrowId, milestoneId);
        if (m.status != MilestoneStatus.DISPUTED) revert InvalidMilestoneState(m.status);

        emit DisputeResolved(escrowId, milestoneId, msg.sender, releaseToRecipient, m.amount);

        if (releaseToRecipient) {
            _release(e, m, escrowId, ReleaseReason.DISPUTE);
        } else {
            _refund(e, m, escrowId, RefundReason.DISPUTE);
        }
    }

    /// @inheritdoc IMilestoneEscrow
    function refundUnsubmitted(uint256 escrowId, uint256 milestoneId) external override nonReentrant {
        EscrowRecord storage e = _requireEscrow(escrowId);
        _requireOperable(e);
        if (block.timestamp <= e.deadline) revert DeadlineNotReached(e.deadline);

        Milestone storage m = _milestone(escrowId, milestoneId);
        if (m.status != MilestoneStatus.PENDING) revert InvalidMilestoneState(m.status);

        _refund(e, m, escrowId, RefundReason.DEADLINE);
    }

    /// @inheritdoc IMilestoneEscrow
    function waiveMilestone(uint256 escrowId, uint256 milestoneId) external override nonReentrant {
        EscrowRecord storage e = _requireEscrow(escrowId);
        if (msg.sender != e.recipient) revert NotRecipient();
        _requireOperable(e);

        Milestone storage m = _milestone(escrowId, milestoneId);
        if (m.status != MilestoneStatus.PENDING) revert InvalidMilestoneState(m.status);

        _refund(e, m, escrowId, RefundReason.WAIVER);
    }

    /// @inheritdoc IMilestoneEscrow
    function getEscrow(uint256 escrowId) external view override returns (EscrowView memory view_) {
        EscrowRecord storage e = _requireEscrow(escrowId);
        view_.payer = e.payer;
        view_.recipient = e.recipient;
        view_.resolver = e.resolver;
        view_.token = e.token;
        view_.totalAmount = e.totalAmount;
        view_.totalDeposited = e.totalDeposited;
        view_.totalReleased = e.totalReleased;
        view_.totalRefunded = e.totalRefunded;
        view_.remaining = e.totalDeposited - e.totalReleased - e.totalRefunded;
        view_.deadline = e.deadline;
        view_.reviewPeriod = e.reviewPeriod;
        view_.status = e.status;
        view_.milestoneCount = _milestones[escrowId].length;
    }

    /// @inheritdoc IMilestoneEscrow
    function getMilestone(uint256 escrowId, uint256 milestoneId)
        external
        view
        override
        returns (Milestone memory)
    {
        _requireEscrow(escrowId);
        return _milestone(escrowId, milestoneId);
    }

    /// @inheritdoc IMilestoneEscrow
    function milestoneCount(uint256 escrowId) external view override returns (uint256) {
        _requireEscrow(escrowId);
        return _milestones[escrowId].length;
    }

    /// @inheritdoc IMilestoneEscrow
    function remainingBalance(uint256 escrowId) external view override returns (uint256) {
        EscrowRecord storage e = _requireEscrow(escrowId);
        return e.totalDeposited - e.totalReleased - e.totalRefunded;
    }

    /// @dev Rejects plain ETH transfers. ETH forced in via selfdestruct can
    ///      still arrive and is not recoverable: there is no withdraw path.
    receive() external payable {
        revert EthNotAccepted();
    }

    fallback() external payable {
        revert EthNotAccepted();
    }

    function _release(EscrowRecord storage e, Milestone storage m, uint256 escrowId, ReleaseReason reason) internal {
        uint256 amount = m.amount;
        m.status = MilestoneStatus.RELEASED;
        e.totalReleased += amount;
        _checkAccounting(e);

        emit PaymentReleased(escrowId, m.id, e.recipient, amount, reason);
        _refresh(e, escrowId);
        _push(IERC20(e.token), e.recipient, amount);
    }

    function _refund(EscrowRecord storage e, Milestone storage m, uint256 escrowId, RefundReason reason) internal {
        uint256 amount = m.amount;
        m.status = MilestoneStatus.REFUNDED;
        e.totalRefunded += amount;
        _checkAccounting(e);

        emit RefundIssued(escrowId, m.id, e.payer, amount, reason);
        _refresh(e, escrowId);
        _push(IERC20(e.token), e.payer, amount);
    }

    function _checkAccounting(EscrowRecord storage e) internal view {
        if (e.totalReleased + e.totalRefunded > e.totalDeposited) revert AccountingInvariant();
    }

    /// @dev Recomputes the escrow status from milestone statuses.
    ///      A single disputed milestone dominates. Terminal mixtures with any
    ///      release become `COMPLETED`. A full refund with nothing released
    ///      becomes `REFUNDED`.
    function _refresh(EscrowRecord storage e, uint256 escrowId) internal {
        EscrowStatus current = e.status;
        if (
            current == EscrowStatus.CANCELLED || current == EscrowStatus.COMPLETED
                || current == EscrowStatus.REFUNDED || current == EscrowStatus.CREATED
        ) {
            return;
        }

        Milestone[] storage rows = _milestones[escrowId];
        uint256 openCount;
        uint256 disputedCount;
        uint256 releasedCount;
        uint256 refundedCount;
        uint256 n = rows.length;
        for (uint256 i; i < n; ++i) {
            MilestoneStatus status = rows[i].status;
            if (status == MilestoneStatus.DISPUTED) disputedCount += 1;
            else if (status == MilestoneStatus.RELEASED) releasedCount += 1;
            else if (status == MilestoneStatus.REFUNDED) refundedCount += 1;
            else openCount += 1;
        }

        EscrowStatus next;
        if (disputedCount > 0) next = EscrowStatus.DISPUTED;
        else if (openCount > 0 && releasedCount > 0) next = EscrowStatus.PARTIALLY_RELEASED;
        else if (openCount > 0) next = EscrowStatus.ACTIVE;
        else if (releasedCount == 0) next = EscrowStatus.REFUNDED;
        else next = EscrowStatus.COMPLETED;

        if (next == current) return;
        e.status = next;
        if (next == EscrowStatus.COMPLETED) emit EscrowCompleted(escrowId);
        else if (next == EscrowStatus.REFUNDED) emit EscrowRefunded(escrowId);
    }

    function _requireOperable(EscrowRecord storage e) internal view {
        EscrowStatus status = e.status;
        if (
            status != EscrowStatus.ACTIVE && status != EscrowStatus.PARTIALLY_RELEASED
                && status != EscrowStatus.DISPUTED
        ) {
            revert InvalidState(status);
        }
    }

    function _requireEscrow(uint256 escrowId) internal view returns (EscrowRecord storage e) {
        e = _escrows[escrowId];
        if (!e.exists) revert EscrowNotFound(escrowId);
    }

    function _milestone(uint256 escrowId, uint256 milestoneId) internal view returns (Milestone storage m) {
        uint256 count = _milestones[escrowId].length;
        if (milestoneId == 0 || milestoneId > count) revert MilestoneNotFound(escrowId, milestoneId);
        m = _milestones[escrowId][milestoneId - 1];
    }

    function _pull(IERC20 token, address from, uint256 amount) internal {
        uint256 beforeBalance = token.balanceOf(address(this));
        token.safeTransferFrom(from, address(this), amount);
        uint256 received = token.balanceOf(address(this)) - beforeBalance;
        if (received != amount) revert UnexpectedBalanceChange(amount, received);
    }

    function _push(IERC20 token, address to, uint256 amount) internal {
        uint256 beforeBalance = token.balanceOf(address(this));
        token.safeTransfer(to, amount);
        uint256 sent = beforeBalance - token.balanceOf(address(this));
        if (sent != amount) revert UnexpectedBalanceChange(amount, sent);
    }
}
