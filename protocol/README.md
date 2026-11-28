# Covenant — Milestone Escrow

Educational, non-custodial escrow for milestone payments.

**This repository is a prototype for developers. It is not audited. Do not deploy it with real funds, and do not connect a wallet that holds anything of value.** Local test accounts and a mintable mock ERC-20 are the only assets the scripts and tests use.

The contract holds deposits itself. There is no owner, no proxy admin, and no sweep function. Parties follow the rules below. A resolver named in a specific escrow can act only on a milestone that is already disputed, and only by paying the recipient or refunding the payer.

## Problem

Marketplace and freelance payments usually sit with a company. That company can delay a payout, rewrite a policy, or lose the balance. A non-custodial escrow replaces that operator with a contract:

- The payer locks an exact token amount.
- The recipient delivers milestone by milestone.
- The contract releases only the allocation for a milestone whose release rule has been met.
- Funds already released cannot be pulled back.
- Undelivered funds can be refunded only on the conditions in this document.

The contract does not judge whether work is good. It enforces who may move a tranche, and when.

## Architecture

One `MilestoneEscrow` contract stores every escrow. Ids start at 1. Milestones are immutable once the escrow is created: descriptions, amounts, deadline, review period, and the three roles cannot be edited.

| Piece | Role |
| --- | --- |
| `src/MilestoneEscrow.sol` | Escrow, accounting, release, dispute, refund |
| `src/interfaces/IMilestoneEscrow.sol` | Types, errors, events, external API |
| `src/mocks/MockERC20.sol` | Mintable test token, 6 decimals. Not a valued asset |
| `test/` | Foundry unit, fuzz, adversarial, and invariant tests |
| `script/` | Local deploy and a scripted example workflow |

OpenZeppelin `SafeERC20` and `ReentrancyGuard` are the only production dependencies. The layout is documented in [docs/architecture.md](docs/architecture.md). Threats and trust assumptions are in [docs/threat-model.md](docs/threat-model.md).

## Escrow lifecycle

```text
CREATED --fund--> ACTIVE
CREATED --cancel--> CANCELLED

ACTIVE --first release, work still open--> PARTIALLY_RELEASED
ACTIVE --any milestone disputed--> DISPUTED
ACTIVE --all milestones refunded--> REFUNDED
ACTIVE --all milestones released--> COMPLETED

PARTIALLY_RELEASED --dispute opens--> DISPUTED
PARTIALLY_RELEASED --every milestone terminal, some value released--> COMPLETED

DISPUTED --open dispute remains--> DISPUTED
DISPUTED --disputes cleared, some release, work still open--> PARTIALLY_RELEASED
DISPUTED --disputes cleared, nothing released, work still open--> ACTIVE
DISPUTED --all terminal, some value released--> COMPLETED
DISPUTED --all refunded, nothing released--> REFUNDED
```

`NONE` is only the zero value for an id that was never created. `CANCELLED` is only an unfunded draft. A funded escrow that later returns every token is `REFUNDED`, not `CANCELLED`.

A dispute freezes **that milestone**. Other milestones in the same escrow can still be submitted, approved, waived, or refunded.

## Milestone lifecycle

| Status | Meaning |
| --- | --- |
| `PENDING` | Funded (or drafted) and not yet submitted |
| `SUBMITTED` | Recipient marked it delivered. Review window is running |
| `DISPUTED` | Payer or recipient opened a dispute. Release and timeout are blocked |
| `RELEASED` | Allocation paid to the recipient. Terminal |
| `REFUNDED` | Allocation returned to the payer. Terminal |

`submittedAt` is set on submission. `approvedAt` is set only when the **payer** approves. A review-timeout release and a resolver release leave `approvedAt` at 0; the `PaymentReleased` event carries the reason (`APPROVAL`, `REVIEW_TIMEOUT`, or `DISPUTE`).

## Timing policy

Two clocks, both chosen when the escrow is created:

- **Deadline.** Last timestamp at which a `PENDING` milestone may be submitted (`block.timestamp <= deadline`). On the next second, anyone may refund a milestone that is still `PENDING`. Submitted work is not refunded merely because the deadline passed.
- **Review period.** Starts at `submittedAt`. Until it elapses, the payer may approve or either party may dispute. After `submittedAt + reviewPeriod`, anyone may release that submitted milestone to the recipient. A dispute opened in time blocks that path.

The review period may extend past the escrow deadline. Bounds: review period is `1` second through 366 days; the deadline must be in the future and within 10 years. Those bounds exist so tests can use short windows. A real deployment, if one were ever appropriate, would choose human-scale values.

## Roles and permissions

| Action | Who | When |
| --- | --- | --- |
| `createEscrow` | Payer (`msg.sender`) | New escrow. Roles, token, total, and milestones are fixed here |
| `fund` | Payer | `CREATED` only. Pulls `totalAmount` |
| `cancel` | Payer | `CREATED` only. No tokens have moved |
| `submitMilestone` | Recipient | `PENDING`, escrow funded, not past deadline |
| `approveMilestone` | Payer | `SUBMITTED` |
| `claimAfterReviewTimeout` | Anyone | `SUBMITTED` and the review period has elapsed |
| `raiseDispute` | Payer or recipient | `SUBMITTED` |
| `resolveDispute` | The named resolver | `DISPUTED`. `true` pays the recipient, `false` refunds the payer |
| `refundUnsubmitted` | Anyone | `PENDING` and `block.timestamp > deadline`. Tokens go to the payer |
| `waiveMilestone` | Recipient | `PENDING` after funding. Voluntary refund |

There is no global administrator. The resolver is not an owner: calling `resolveDispute` on a milestone that is not disputed reverts, and the resolver cannot choose an arbitrary recipient.

## Accounting

For each escrow, after every successful call:

```text
totalDeposited = totalReleased + totalRefunded + remainingBalance
```

`remainingBalance` is tracked per escrow. It is not "whatever tokens happen to sit on the contract." A direct token transfer to the contract is **not** credited and **cannot** be skimmed. That donation is stuck. This is deliberate: a skim function is an admin withdrawal.

The sum of milestone amounts is checked against `totalAmount` at creation and is not changed later. Each milestone is released or refunded at most once, for its full allocation. This prototype does not split a tranche.

### Token assumptions

- The token must move the exact amount on both deposit and payout. The contract measures `balanceOf` around every transfer and reverts with `UnexpectedBalanceChange` otherwise.
- Fee-on-transfer and rebasing tokens are unsupported.
- Tokens that return `false` are rejected by OpenZeppelin `SafeERC20`.
- Tokens that return no boolean are accepted if the balance delta matches.
- A token with no code (an EOA) is rejected at creation.
- If the token later adds a fee, blacklist, or pause, funds already inside the contract can become stuck. That is a token trust assumption, not an admin key.

## Contract interface

Create and fund:

```solidity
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
```

`descriptions` is a reference the parties agree on (plain text or a content id). The contract does not fetch or interpret it. Empty strings are rejected. Each description is capped at 256 bytes. At most 32 milestones.

Lifecycle calls: `submitMilestone`, `approveMilestone`, `claimAfterReviewTimeout`, `raiseDispute`, `resolveDispute`, `refundUnsubmitted`, `waiveMilestone`.

Views: `getEscrow`, `getMilestone`, `milestoneCount`, `remainingBalance`, `escrowCount`.

Events: `EscrowCreated`, `EscrowFunded`, `MilestoneSubmitted`, `MilestoneApproved`, `PaymentReleased`, `DisputeRaised`, `DisputeResolved`, `RefundIssued`, `EscrowCompleted`, `EscrowCancelled`, `EscrowRefunded`.

`EscrowFunded` and `EscrowRefunded` are in addition to the core activity set so a deposit and a full refund can be reconstructed without inferring them only from token transfers.

## Local setup

Requirements: [Foundry](https://book.getfoundry.sh/) (this tree was built with forge 1.10.0), Solidity 0.8.28, and Git. OpenZeppelin Contracts v5.2.0 and forge-std are vendored under `lib/`.

```bash
cd protocol
forge build
forge test
```

Verbose traces for one test:

```bash
forge test --match-test test_example_discoveryBuildAndDisputedLaunch -vv
```

Invariant suite only:

```bash
forge test --match-contract MilestoneEscrowInvariantTest -vv
```

### Example workflow

`test/ExampleWorkflow.t.sol` is the executable example: fund three milestones, approve the first, dispute the second, let the resolver refund it, and refund the unsubmitted third after the deadline.

To simulate the same path with the public Anvil development keys (never use these keys anywhere real):

```bash
# terminal A
anvil

# terminal B, from protocol/
forge script script/ExampleWorkflow.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --broadcast
```

Deploy only the contracts:

```bash
forge script script/Deploy.s.sol --rpc-url http://127.0.0.1:8545 --broadcast
```

The Anvil addresses used by the example script:

| Role | Address |
| --- | --- |
| Payer | `0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266` |
| Recipient | `0x70997970C51812dc3A010C7d01b50e0d17dc79C8` |
| Resolver | `0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC` |

`MockERC20.mint` is permissionless on purpose. It is a test double.

## Security considerations

Mitigations that are actually in the code:

- Checks-effects-interactions on fund, release, and refund. Accounting moves before the token call.
- `ReentrancyGuard` on every function that transfers tokens, including cross-function reentry (a payout callback cannot waive or fund again).
- Exact balance deltas. Fee-on-transfer deposits revert, so they are not accepted and then trapped.
- No `owner`, `sweep`, `withdraw`, or upgrade path. Plain ETH transfers revert. ETH forced in by selfdestruct is still unrecoverable.
- Milestone ids and status gates reject duplicate release, duplicate refund, and approval of a disputed tranche.
- Solidity 0.8 checked arithmetic.
- Creation rejects zero addresses, role collisions (payer, recipient, and resolver are three distinct accounts), empty or oversized milestone lists, zero amounts, and totals that do not match the sum.

What this does **not** prove:

- No audit has been done. Tests are not an audit.
- The resolver is trusted for disputed tranches. A resolver who always pays one side can do that, and only that, for milestones the parties have disputed.
- The contract cannot tell a real delivery from an empty submission. The payer must dispute inside the review window or the timeout pays the recipient.
- A silent resolver freezes disputed funds forever. There is no override. That is an accepted liveness limit.
- Malicious or upgradeable tokens can freeze balances (pause, blacklist, fee added later).
- Description strings are not a content-addressed commitment unless the parties put a hash or CID there themselves.
- Validator-level timestamp drift of a few seconds can move a deadline across a block. The policy uses `block.timestamp` knowingly.

Read [docs/threat-model.md](docs/threat-model.md) before treating any of the above as closed.

## Known limitations

- Full-tranche outcomes only. No partial milestone payment and no partial dispute split.
- No cancellation of a funded escrow by one party. Unsubmitted work waits for the deadline, a recipient waiver, or a dispute.
- No meta-transactions, no ERC-2612 integration, no permit-based funding.
- Descriptions are stored on-chain and capped at 256 bytes.
- At most 32 milestones, to keep loops bounded.
- Donated tokens and forced ETH are stuck.
- `MockERC20` must never be used as a production currency.
- Not safe for mainnet, testnet value, or user funds.

## Roadmap

Not scheduled. Reasonable follow-ups, each of which would need its own review:

- Optional split resolution (`toRecipient + toPayer == amount`) under the same resolver constraint.
- EIP-1167 clones if per-escrow isolation becomes more important than a single accounting surface.
- A content hash instead of a raw string.
- A bounded keeper bounty for timeout release, paid from the tranche, so the "anyone may call" path has an incentive.

## License

MIT. See [LICENSE](LICENSE). OpenZeppelin Contracts and forge-std keep their own licenses under `lib/`.
