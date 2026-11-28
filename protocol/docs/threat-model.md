# Threat model

Scope: `MilestoneEscrow` as implemented in this repository, used with a non-rebasing ERC-20 that transfers exact amounts. Out of scope: wallet malware, RPC trust, front-end bugs, and any deployment that holds real value. This prototype is not audited and the residual risks below are unresolved.

## Assets

| Asset | Where it sits |
| --- | --- |
| Deposited token balances | Inside `MilestoneEscrow`, attributed per escrow id |
| Release entitlement | Recipient, per milestone, only after a release rule |
| Refund entitlement | Payer, per milestone, only after a refund rule |
| The right to decide a disputed tranche | The resolver named at creation, and nobody else |

Already-released tokens are the recipient's. The contract has no clawback.

## Actors

| Actor | Trust |
| --- | --- |
| Payer | Untrusted. Can refuse to approve, can dispute, cannot withdraw a funded tranche unilaterally before the rules allow |
| Recipient | Untrusted. Can submit without delivering off-chain, can waive, can dispute. Cannot pay themselves except through approve, timeout, or a resolver release |
| Resolver | **Trusted for disputed milestones only.** Can send a disputed tranche entirely to the recipient or entirely to the payer. Cannot touch a milestone that is not disputed. Cannot redirect funds to a third address |
| Keepers / anyone | Untrusted. May call the timeout release and the post-deadline refund. Both have fixed recipients |
| Token contract | **Trusted to be exact, non-rebasing, and not hostile.** See token assumptions in the README |
| Contract deployer | Untrusted after deployment. Deployment confers no role. There is no owner |
| Miners / validators | Can shift `block.timestamp` slightly. Deadlines are timestamp-based on purpose |

"Trusted" here means the design breaks if they misbehave in the way named. It does not mean the code checks their honesty.

## Invariants the tests lock

1. `totalDeposited = totalReleased + totalRefunded + remaining` for every escrow.
2. Sum of milestone amounts equals `totalAmount`.
3. Sum of `RELEASED` milestone amounts equals `totalReleased`. Same for `REFUNDED` and `totalRefunded`.
4. The mock token balance of the contract equals the sum of remaining balances, unless someone donates tokens. Donations are not withdrawable. The invariant suite does not donate; a unit test shows a donation stuck on the contract.
5. A milestone moves to `RELEASED` or `REFUNDED` at most once.
6. `COMPLETED` implies remaining is 0 and something was released. `REFUNDED` implies remaining is 0 and nothing was released. `CANCELLED` and `CREATED` imply nothing was deposited.
7. Reentering token callbacks that swallow reverts cannot double-pull a deposit, double-pay a milestone, or waive a sibling tranche mid-release.

These are test properties, not an audit conclusion.

## Threats and what the code does

### Reentrancy

**Threat.** Token `transfer` or `transferFrom` calls back into `fund`, `approveMilestone`, `claimAfterReviewTimeout`, `resolveDispute`, `refundUnsubmitted`, or `waiveMilestone`.

**Mitigation.** Status and ledger updates happen before the token call. `nonReentrant` blocks the second entry. Tests use a token that catches the inner revert (so the outer call can still succeed) and check that funds move once.

**Residual.** A callback into `raiseDispute` or `submitMilestone` is not guarded, because those functions do not move tokens. A recipient contract can dispute a *different* submitted milestone in the same transaction as a payout. That is an allowed action, not a theft. A token that reenters and does not swallow the revert rolls the outer call back; the user sees a failed transaction rather than a loss.

### Unauthorized release or refund

**Threat.** Recipient approves, payer submits, outsider resolves, payer waives.

**Mitigation.** Distinct custom errors: `NotPayer`, `NotRecipient`, `NotParty`, `NotResolver`. Fuzz test: any caller other than the payer cannot approve.

**Residual.** If two of the three roles are the same account, that account would have a combined power. Creation rejects payer = recipient, resolver = payer, and resolver = recipient.

### Duplicate release

**Threat.** Approve twice, or approve and then claim the timeout, or resolve a milestone that was already paid.

**Mitigation.** The status gate is `SUBMITTED` for approve and claim, and `DISPUTED` for resolve. The first success moves the milestone to `RELEASED` or `REFUNDED`. The second call reverts `InvalidMilestoneState`.

### Invalid transitions

**Threat.** Refund a submitted milestone because the deadline passed. Approve a pending milestone. Submit after the deadline. Cancel after funding. Fund twice.

**Mitigation.** Explicit status and timestamp checks. `refundUnsubmitted` requires `PENDING` and `block.timestamp > deadline`. Submit requires `block.timestamp <= deadline`. Cancel and fund require `CREATED`.

**Residual.** At the exact deadline second, submit is still allowed and refund is not. One second later the opposite is true. Callers who wait until the deadline timestamp should not assume both windows are open.

### Integer overflow

**Threat.** Milestone sums or ledger totals wrap.

**Mitigation.** Solidity 0.8.28 checked arithmetic. A sum that overflows reverts inside `createEscrow`. Ledger updates that would exceed `totalDeposited` revert with `AccountingInvariant` before the token move. That second check is defensive; the status machine should make it unreachable.

### Incorrect token accounting

**Threat.** Fee-on-transfer, missing return values, tokens that report success and move nothing, donations mixed into escrow balances.

**Mitigation.** `SafeERC20` plus a measured balance delta. Fee-on-transfer and short transfers revert. Returnless tokens are accepted only if the delta matches. Donations are ignored by `remainingBalance` and there is no skim.

**Residual.** A token that rebases balances down after a successful exact deposit breaks the invariant later. A token that pauses or blacklists the contract freezes every escrow denominated in it. Users must trust the token for the life of the escrow. The contract cannot migrate tokens.

### External-call failure

**Threat.** Payout returns false or reverts, leaving accounting updated in a way that desynchronizes balances.

**Mitigation.** The token call is last. A revert undoes storage. A `false` return is turned into a revert by `SafeERC20`. A successful return with the wrong delta reverts `UnexpectedBalanceChange`.

**Residual.** If the token succeeds, returns the right delta, and later confiscates the balance (blacklist), the escrow's books still show the milestone as released or refunded. The books describe what the escrow sent, not what a punitive token does afterwards.

### Zero addresses and bad configuration

**Threat.** Escrow with no recipient, resolver equal to a party, empty milestone, total that does not match the parts, deadline in the past.

**Mitigation.** `createEscrow` reverts before writing. Fuzz: any declared total above the real sum reverts `TotalMismatch`.

### Replay and repeated actions

**Threat.** Same milestone id submitted, funded, or resolved twice.

**Mitigation.** Status machine, not a nonce. There is no signature scheme, so there is no signature replay surface. Replaying a transaction from the mempool does not apply: Ethereum transactions are nonce-ordered by the caller. A second identical call reverts on state.

### Denial of service

**Threat.** One huge milestone array, or one dispute, freezes unrelated escrows or unrelated milestones.

**Mitigation.** Milestone count is capped at 32. Escrows are independent except that they share the contract's code. A dispute changes only that milestone's status; siblings remain usable. The shared contract is still a shared-code risk.

**Residual.** A disputed milestone is stuck until its resolver acts. No timeout on the resolver. Documented, and not "fixed" with an admin key, because an admin key would be a custodian.

### Payer or recipient grief

**Threat.** Payer never approves. Recipient never submits.

**Mitigation.** Silence by the payer is bounded by `reviewPeriod`: anyone may then pay the recipient. Silence by the recipient is bounded by `deadline`: anyone may then refund the payer. The recipient may also waive early.

**Residual.** The payer who disputes every submission forces the resolver into the loop. If the resolver is the payer's friend, the recipient is unprotected. Parties choose the resolver. The contract does not provide a default arbitrator and does not claim to.

### Hidden administrator

**Threat.** An unused owner, upgrade, or sweep that a later caller discovers.

**Mitigation.** No such functions. A unit test calls `owner()`, `sweep(address)`, and `withdraw(address,uint256)` and expects the calls to fail. `receive` and `fallback` revert. There is no `selfdestruct` in this contract. Forced ETH via another contract's selfdestruct can still arrive and cannot be removed.

### Timestamp manipulation

**Threat.** A validator moves a deadline or review window by a few seconds.

**Mitigation.** None beyond documentation. The windows are the product. Do not use sub-minute deadlines for anything that matters. The 1-second minimum exists so tests and local demos can exercise the timeout; it is not a recommendation.

### Front-running

**Threat.** A payer sees a timeout claim in the mempool and front-runs a dispute, or a recipient front-runs a dispute with a claim in the same block where the window ends.

**Mitigation.** At `submittedAt + reviewPeriod` both dispute and claim are valid until one is mined. Ordering is the sequencer's. The payer who cares must dispute before the window ends, with a margin.

## Residual risk summary

| Risk | Status |
| --- | --- |
| No independent audit | Open. Do not use with real funds |
| Resolver honesty on disputed tranches | Accepted. Chosen by the parties, constrained to the disputed amount |
| Resolver liveness | Open. Disputed funds can stick forever |
| Token pause, fee upgrade, rebase, blacklist | Open. Token is a trust assumption |
| Shared contract bug affects every escrow | Accepted for this prototype |
| Donated tokens and forced ETH stuck | Accepted. The alternative is an admin sweep |
| Work quality is not enforced by code | Accepted. The payer and the resolver are the judges |
| Timestamp granularity | Accepted |

If a later change adds an owner, a pause, a skim, or an upgrade, this threat model is void and the contract is no longer non-custodial.
