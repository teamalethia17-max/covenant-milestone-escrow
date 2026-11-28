# Architecture

Covenant is a single-contract escrow. `MilestoneEscrow` keeps every agreement in its own storage. There is no factory and no clone. One address makes the accounting invariant easy to state and removes an admin who would otherwise deploy or upgrade children.

This document describes the prototype as built. It is not a production specification.

## Components

```text
payer  --approve / fund / cancel-->  MilestoneEscrow  --ERC-20--> recipient
recipient --submit / waive--------->        |                         ^
resolver  --resolveDispute--------->        |                         |
anyone    --timeout / deadline refund       +---- holds the deposit --+
```

| Module | Responsibility |
| --- | --- |
| `IMilestoneEscrow` | Enums, milestone and view structs, errors, events, the external surface |
| `MilestoneEscrow` | State machine, per-escrow ledgers, token pull and push |
| `MockERC20` | Local test token used by scripts. Not part of the trust model |
| Foundry tests | Rules, adversarial tokens, invariant handler |
| `script/Deploy.s.sol` | Deploy escrow + mock token |
| `script/ExampleWorkflow.s.sol` | Scripted payer / recipient / resolver flow on Anvil dev keys |

OpenZeppelin is used only for `SafeERC20` and `ReentrancyGuard`. The escrow does not inherit `Ownable`, `AccessControl`, or any proxy.

## Storage

```text
escrowCount
_escrows[id] = {
  payer, recipient, resolver, token,
  totalAmount, totalDeposited, totalReleased, totalRefunded,
  deadline, reviewPeriod, status, exists
}
_milestones[id][index] = {
  id,            // 1-based, equal to index + 1
  description,
  amount,
  status,
  submittedAt,
  approvedAt
}
```

Ids are allocated with `++escrowCount` and never reused. A missing id has `exists == false` and every view reverts with `EscrowNotFound`. Milestone id `0` is never valid.

`EscrowRecord` is private. Callers use `getEscrow`, which returns a memory view including `remaining = totalDeposited - totalReleased - totalRefunded`.

## Why creation and funding are separate

`CREATED` must be observable. Creation checks parties, the token's code size, the milestone sum, and the clocks, but it does not pull tokens. The payer then calls `fund`, or `cancel` if they never deposit.

`fund` is the only path that increases `totalDeposited`, and it does so by exactly `totalAmount`. A second fund reverts because the status is no longer `CREATED`.

## State machine

Escrow status is not a free-floating flag. After every milestone change that can finish or freeze a tranche, `_refresh` derives it:

1. Any milestone `DISPUTED` → escrow `DISPUTED`.
2. Else if some milestones are still `PENDING` or `SUBMITTED` and at least one is `RELEASED` → `PARTIALLY_RELEASED`.
3. Else if some are still open and none are released → `ACTIVE`.
4. Else if none are released (everything refunded) → `REFUNDED`.
5. Else → `COMPLETED`.

`CREATED` and `CANCELLED` are not produced by `_refresh`. `_refresh` returns immediately on those, and on the two terminal states, so a completed escrow cannot be reopened.

Operable states for submit, approve, dispute, refund, waive, and timeout are only `ACTIVE`, `PARTIALLY_RELEASED`, and `DISPUTED`.

### Milestone transitions

```text
PENDING --submit (recipient, before or at deadline)--> SUBMITTED
PENDING --waive (recipient)--> REFUNDED
PENDING --refundUnsubmitted (anyone, after deadline)--> REFUNDED

SUBMITTED --approve (payer)--> RELEASED
SUBMITTED --claimAfterReviewTimeout (anyone, window elapsed)--> RELEASED
SUBMITTED --raiseDispute (payer or recipient)--> DISPUTED

DISPUTED --resolve(true) (resolver)--> RELEASED
DISPUTED --resolve(false) (resolver)--> REFUNDED
```

No other edges exist. In particular:

- A released milestone cannot be disputed, refunded, or released again.
- A disputed milestone cannot be approved and cannot be claimed on the review timeout.
- A submitted milestone cannot be refunded just because the deadline passed. The payer's tools are approve, dispute, or silence (silence pays the recipient when the review period ends).
- The recipient cannot submit after the deadline. They can still be paid for work submitted on time.

## Money movement

Both token directions use the same pattern:

1. Update milestone status and the escrow ledger.
2. Emit the milestone event.
3. Recompute escrow status and emit `EscrowCompleted` or `EscrowRefunded` if this call was the one that terminated it.
4. Transfer tokens with `SafeERC20`.
5. Require the contract's token balance to have changed by exactly the milestone amount.

If step 4 or 5 reverts, the whole transaction reverts, including the accounting. A fee-on-transfer token therefore cannot be funded: `fund` reverts with `UnexpectedBalanceChange` and the escrow stays `CREATED`.

`nonReentrant` covers `fund`, `approveMilestone`, `claimAfterReviewTimeout`, `resolveDispute`, `refundUnsubmitted`, and `waiveMilestone`. A token callback during a payout cannot re-enter a second payout, a second deposit, or a waiver. `submitMilestone`, `raiseDispute`, and `cancel` do not transfer tokens.

## Events and reconstruction

An indexer can rebuild the public story from events:

| Event | What it records |
| --- | --- |
| `EscrowCreated` | Id, payer, recipient, resolver, token, total, clocks, milestone count |
| `EscrowFunded` | Deposit amount. Equals `totalAmount` |
| `MilestoneSubmitted` | Id pair, recipient, timestamp |
| `MilestoneApproved` | Payer approval only. Timeout and resolver releases do not emit this |
| `PaymentReleased` | Amount and `ReleaseReason` |
| `DisputeRaised` | Who raised it |
| `DisputeResolved` | Resolver and the boolean outcome, before the payment or refund event |
| `RefundIssued` | Amount and `RefundReason` (`DEADLINE`, `WAIVER`, `DISPUTE`) |
| `EscrowCompleted` | Terminal, at least one release |
| `EscrowCancelled` | Unfunded draft dropped |
| `EscrowRefunded` | Terminal, every tranche refunded |

Milestone amounts and descriptions are not repeated on every event. They are fixed at `EscrowCreated` time and available from `getMilestone`. Descriptions themselves are only in contract storage, not in `EscrowCreated` (the event carries the count). Indexers that need the text must read storage or logs of the creation transaction input.

## Gas and bounds

Loops are bounded by `MAX_MILESTONES` (32). Descriptions are bounded by 256 bytes so a create call cannot be an unbounded string write. `_refresh` scans the milestone array once per state-changing settlement. That is acceptable at this cap and is the reason the cap exists.

## What is intentionally not here

- **No per-escrow clone.** Isolation is by id, not by address. A bug in the shared contract affects every escrow. That is a conscious prototype tradeoff, called out in the threat model.
- **No partial payments.** The resolver chooses a side, not a ratio.
- **No oracle and no evidence store.** Quality is a human decision by the payer or the resolver.
- **No rescue function.** Stuck donations and frozen token balances stay stuck.
