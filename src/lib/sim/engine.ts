/** Local mirror of MilestoneEscrow rules. Not a chain. Not real funds. */

export const UNIT = 1_000_000;
export const MAX_MILESTONES = 32;
export const MAX_DESCRIPTION_BYTES = 256;
export const MAX_REVIEW_PERIOD = 366 * 24 * 60 * 60;
export const MAX_DEADLINE_WINDOW = 3660 * 24 * 60 * 60;
export const GENESIS = 1_735_689_600;

export type PartyId = "payer" | "recipient" | "resolver";

export const PARTIES: Record<
  PartyId,
  { id: PartyId; role: string; name: string; address: string }
> = {
  payer: {
    id: "payer",
    role: "Payer",
    name: "Ada Vale",
    address: "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266",
  },
  recipient: {
    id: "recipient",
    role: "Recipient",
    name: "Northline",
    address: "0x70997970C51812dc3A010C7d01b50e0d17dc79C8",
  },
  resolver: {
    id: "resolver",
    role: "Resolver",
    name: "Quill",
    address: "0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC",
  },
};

export type EscrowStatus =
  | "CREATED"
  | "ACTIVE"
  | "PARTIALLY_RELEASED"
  | "COMPLETED"
  | "DISPUTED"
  | "CANCELLED"
  | "REFUNDED";

export type MilestoneStatus = "PENDING" | "SUBMITTED" | "RELEASED" | "DISPUTED" | "REFUNDED";

export type ReleaseReason = "APPROVAL" | "REVIEW_TIMEOUT" | "DISPUTE";
export type RefundReason = "DEADLINE" | "WAIVER" | "DISPUTE";

export type Milestone = {
  id: number;
  description: string;
  amount: number;
  status: MilestoneStatus;
  submittedAt: number;
  approvedAt: number;
};

export type Escrow = {
  id: number;
  /** Desk-only name. Not stored by the contract. */
  label: string;
  payer: PartyId;
  recipient: PartyId;
  resolver: PartyId;
  totalAmount: number;
  totalDeposited: number;
  totalReleased: number;
  totalRefunded: number;
  deadline: number;
  reviewPeriod: number;
  status: EscrowStatus;
  milestones: Milestone[];
};

export type LedgerEvent = {
  id: number;
  at: number;
  name: string;
  detail: string;
};

export type SimState = {
  now: number;
  balances: Record<PartyId, number>;
  contractBalance: number;
  escrows: Escrow[];
  events: LedgerEvent[];
  nextEvent: number;
};

export type Result = { ok: true; state: SimState } | { ok: false; error: string };

const OPERABLE = new Set<EscrowStatus>(["ACTIVE", "PARTIALLY_RELEASED", "DISPUTED"]);

export function remaining(e: Escrow): number {
  return e.totalDeposited - e.totalReleased - e.totalRefunded;
}

export function booksHold(state: SimState): number {
  return state.escrows.reduce((sum, e) => sum + remaining(e), 0);
}

export function formatUnits(units: number): string {
  const sign = units < 0 ? "-" : "";
  const abs = Math.abs(Math.trunc(units));
  const whole = Math.floor(abs / UNIT);
  const frac = abs % UNIT;
  const wholeText = whole.toLocaleString("en-US");
  if (frac === 0) return `${sign}${wholeText}`;
  const fracText = String(frac).padStart(6, "0").replace(/0+$/, "");
  return `${sign}${wholeText}.${fracText}`;
}

export function formatWhen(unix: number): string {
  return new Intl.DateTimeFormat("en-GB", {
    timeZone: "UTC",
    day: "2-digit",
    month: "short",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).format(new Date(unix * 1000));
}

export function shortAddress(address: string): string {
  return `${address.slice(0, 6)}…${address.slice(-4)}`;
}

export function blankState(): SimState {
  return {
    now: GENESIS,
    balances: { payer: 250_000 * UNIT, recipient: 0, resolver: 0 },
    contractBalance: 0,
    escrows: [],
    events: [],
    nextEvent: 1,
  };
}

export function exampleState(): SimState {
  let state = blankState();
  state = unwrap(
    createEscrow(state, "payer", {
      label: "Harbor site",
      descriptions: ["Discovery", "Build", "Launch"],
      amounts: [4_000 * UNIT, 12_000 * UNIT, 6_000 * UNIT],
      deadline: GENESIS + 30 * 86_400,
      reviewPeriod: 7 * 86_400,
    }),
  );
  state = unwrap(fund(state, "payer", 1));
  state = unwrap(submitMilestone(state, "recipient", 1, 1));
  state = unwrap(approveMilestone(state, "payer", 1, 1));
  state = unwrap(submitMilestone(state, "recipient", 1, 2));
  state = unwrap(
    createEscrow(state, "payer", {
      label: "Cutover notes",
      descriptions: ["Runbook and rollback"],
      amounts: [8_000 * UNIT],
      deadline: GENESIS + 45 * 86_400,
      reviewPeriod: 60,
    }),
  );
  return state;
}

export function createEscrow(
  state: SimState,
  actor: PartyId,
  input: {
    label: string;
    descriptions: string[];
    amounts: number[];
    deadline: number;
    reviewPeriod: number;
  },
): Result {
  if (actor !== "payer") return fail("Only Ada Vale opens escrows on this desk.");
  const descriptions = input.descriptions.map((d) => d.trim());
  const amounts = input.amounts;
  if (descriptions.length === 0) return fail("NoMilestones");
  if (descriptions.length !== amounts.length) return fail("LengthMismatch");
  if (descriptions.length > MAX_MILESTONES) return fail("TooManyMilestones");
  if (input.reviewPeriod <= 0 || input.reviewPeriod > MAX_REVIEW_PERIOD) return fail("InvalidReviewPeriod");
  if (input.deadline <= state.now) return fail("DeadlineNotFuture");
  if (input.deadline > state.now + MAX_DEADLINE_WINDOW) return fail("DeadlineTooFar");

  let sum = 0;
  for (let i = 0; i < amounts.length; i++) {
    const amount = amounts[i];
    if (!Number.isInteger(amount) || amount <= 0) return fail("ZeroMilestoneAmount");
    const length = byteLength(descriptions[i] ?? "");
    if (length === 0) return fail("EmptyDescription");
    if (length > MAX_DESCRIPTION_BYTES) return fail("DescriptionTooLong");
    sum += amount;
  }

  const next = clone(state);
  const id = next.escrows.length + 1;
  const milestones: Milestone[] = descriptions.map((description, i) => ({
    id: i + 1,
    description,
    amount: amounts[i] ?? 0,
    status: "PENDING",
    submittedAt: 0,
    approvedAt: 0,
  }));
  next.escrows.push({
    id,
    label: input.label.trim() || `Escrow ${id}`,
    payer: "payer",
    recipient: "recipient",
    resolver: "resolver",
    totalAmount: sum,
    totalDeposited: 0,
    totalReleased: 0,
    totalRefunded: 0,
    deadline: input.deadline,
    reviewPeriod: input.reviewPeriod,
    status: "CREATED",
    milestones,
  });
  pushEvent(next, "EscrowCreated", `#${id} · ${formatUnits(sum)} mUSD · ${milestones.length} milestones`);
  return ok(next);
}

export function fund(state: SimState, actor: PartyId, id: number): Result {
  const e = find(state, id);
  if (!e) return fail("EscrowNotFound");
  if (actor !== e.payer) return fail("NotPayer");
  if (e.status !== "CREATED") return fail("InvalidState");
  if (state.balances.payer < e.totalAmount) return fail("InsufficientBalance");
  const next = clone(state);
  const row = must(next, id);
  row.totalDeposited = row.totalAmount;
  row.status = "ACTIVE";
  next.balances.payer -= row.totalAmount;
  next.contractBalance += row.totalAmount;
  pushEvent(next, "EscrowFunded", `#${id} locked ${formatUnits(row.totalAmount)} mUSD`);
  return ok(next);
}

export function cancel(state: SimState, actor: PartyId, id: number): Result {
  const e = find(state, id);
  if (!e) return fail("EscrowNotFound");
  if (actor !== e.payer) return fail("NotPayer");
  if (e.status !== "CREATED") return fail("InvalidState");
  const next = clone(state);
  must(next, id).status = "CANCELLED";
  pushEvent(next, "EscrowCancelled", `#${id} cancelled before funding`);
  return ok(next);
}

export function submitMilestone(state: SimState, actor: PartyId, id: number, mid: number): Result {
  const e = find(state, id);
  if (!e) return fail("EscrowNotFound");
  if (actor !== e.recipient) return fail("NotRecipient");
  if (!OPERABLE.has(e.status)) return fail("InvalidState");
  if (state.now > e.deadline) return fail("DeadlinePassed");
  const m = e.milestones.find((item) => item.id === mid);
  if (!m) return fail("MilestoneNotFound");
  if (m.status !== "PENDING") return fail("InvalidMilestoneState");
  const next = clone(state);
  const row = milestone(next, id, mid);
  row.status = "SUBMITTED";
  row.submittedAt = next.now;
  pushEvent(next, "MilestoneSubmitted", `#${id}.${mid} ${row.description}`);
  return ok(next);
}

export function approveMilestone(state: SimState, actor: PartyId, id: number, mid: number): Result {
  const e = find(state, id);
  if (!e) return fail("EscrowNotFound");
  if (actor !== e.payer) return fail("NotPayer");
  if (!OPERABLE.has(e.status)) return fail("InvalidState");
  const m = e.milestones.find((item) => item.id === mid);
  if (!m) return fail("MilestoneNotFound");
  if (m.status !== "SUBMITTED") return fail("InvalidMilestoneState");
  const next = clone(state);
  const row = milestone(next, id, mid);
  row.approvedAt = next.now;
  pushEvent(next, "MilestoneApproved", `#${id}.${mid} approved by payer`);
  release(next, id, mid, "APPROVAL");
  return ok(next);
}

export function claimAfterReviewTimeout(state: SimState, _actor: PartyId, id: number, mid: number): Result {
  const e = find(state, id);
  if (!e) return fail("EscrowNotFound");
  if (!OPERABLE.has(e.status)) return fail("InvalidState");
  const m = e.milestones.find((item) => item.id === mid);
  if (!m) return fail("MilestoneNotFound");
  if (m.status !== "SUBMITTED") return fail("InvalidMilestoneState");
  const readyAt = m.submittedAt + e.reviewPeriod;
  if (state.now < readyAt) return fail("ReviewPeriodNotElapsed");
  const next = clone(state);
  release(next, id, mid, "REVIEW_TIMEOUT");
  return ok(next);
}

export function raiseDispute(state: SimState, actor: PartyId, id: number, mid: number): Result {
  const e = find(state, id);
  if (!e) return fail("EscrowNotFound");
  if (actor !== e.payer && actor !== e.recipient) return fail("NotParty");
  if (!OPERABLE.has(e.status)) return fail("InvalidState");
  const m = e.milestones.find((item) => item.id === mid);
  if (!m) return fail("MilestoneNotFound");
  if (m.status !== "SUBMITTED") return fail("InvalidMilestoneState");
  const next = clone(state);
  milestone(next, id, mid).status = "DISPUTED";
  pushEvent(next, "DisputeRaised", `#${id}.${mid} by ${PARTIES[actor].role.toLowerCase()}`);
  refresh(must(next, id), next);
  return ok(next);
}

export function resolveDispute(
  state: SimState,
  actor: PartyId,
  id: number,
  mid: number,
  releaseToRecipient: boolean,
): Result {
  const e = find(state, id);
  if (!e) return fail("EscrowNotFound");
  if (actor !== e.resolver) return fail("NotResolver");
  if (!OPERABLE.has(e.status)) return fail("InvalidState");
  const m = e.milestones.find((item) => item.id === mid);
  if (!m) return fail("MilestoneNotFound");
  if (m.status !== "DISPUTED") return fail("InvalidMilestoneState");
  const next = clone(state);
  pushEvent(
    next,
    "DisputeResolved",
    `#${id}.${mid} ${releaseToRecipient ? "pay recipient" : "refund payer"}`,
  );
  if (releaseToRecipient) release(next, id, mid, "DISPUTE");
  else refund(next, id, mid, "DISPUTE");
  return ok(next);
}

export function refundUnsubmitted(state: SimState, _actor: PartyId, id: number, mid: number): Result {
  const e = find(state, id);
  if (!e) return fail("EscrowNotFound");
  if (!OPERABLE.has(e.status)) return fail("InvalidState");
  if (state.now <= e.deadline) return fail("DeadlineNotReached");
  const m = e.milestones.find((item) => item.id === mid);
  if (!m) return fail("MilestoneNotFound");
  if (m.status !== "PENDING") return fail("InvalidMilestoneState");
  const next = clone(state);
  refund(next, id, mid, "DEADLINE");
  return ok(next);
}

export function waiveMilestone(state: SimState, actor: PartyId, id: number, mid: number): Result {
  const e = find(state, id);
  if (!e) return fail("EscrowNotFound");
  if (actor !== e.recipient) return fail("NotRecipient");
  if (!OPERABLE.has(e.status)) return fail("InvalidState");
  const m = e.milestones.find((item) => item.id === mid);
  if (!m) return fail("MilestoneNotFound");
  if (m.status !== "PENDING") return fail("InvalidMilestoneState");
  const next = clone(state);
  refund(next, id, mid, "WAIVER");
  return ok(next);
}

export function advanceTime(state: SimState, seconds: number): SimState {
  const next = clone(state);
  next.now += Math.max(0, Math.trunc(seconds));
  return next;
}

function release(state: SimState, id: number, mid: number, reason: ReleaseReason) {
  const e = must(state, id);
  const m = e.milestones.find((item) => item.id === mid);
  if (!m) return;
  m.status = "RELEASED";
  e.totalReleased += m.amount;
  state.contractBalance -= m.amount;
  state.balances[e.recipient] += m.amount;
  pushEvent(state, "PaymentReleased", `#${id}.${mid} ${formatUnits(m.amount)} mUSD · ${reason}`);
  refresh(e, state);
}

function refund(state: SimState, id: number, mid: number, reason: RefundReason) {
  const e = must(state, id);
  const m = e.milestones.find((item) => item.id === mid);
  if (!m) return;
  m.status = "REFUNDED";
  e.totalRefunded += m.amount;
  state.contractBalance -= m.amount;
  state.balances[e.payer] += m.amount;
  pushEvent(state, "RefundIssued", `#${id}.${mid} ${formatUnits(m.amount)} mUSD · ${reason}`);
  refresh(e, state);
}

function refresh(e: Escrow, state: SimState) {
  if (e.status === "CANCELLED" || e.status === "COMPLETED" || e.status === "REFUNDED" || e.status === "CREATED") {
    return;
  }
  let openCount = 0;
  let disputedCount = 0;
  let releasedCount = 0;
  let refundedCount = 0;
  for (const m of e.milestones) {
    if (m.status === "DISPUTED") disputedCount += 1;
    else if (m.status === "RELEASED") releasedCount += 1;
    else if (m.status === "REFUNDED") refundedCount += 1;
    else openCount += 1;
  }
  let next: EscrowStatus;
  if (disputedCount > 0) next = "DISPUTED";
  else if (openCount > 0 && releasedCount > 0) next = "PARTIALLY_RELEASED";
  else if (openCount > 0) next = "ACTIVE";
  else if (releasedCount === 0) next = "REFUNDED";
  else next = "COMPLETED";
  if (next === e.status) return;
  e.status = next;
  if (next === "COMPLETED") pushEvent(state, "EscrowCompleted", `#${e.id} settled`);
  if (next === "REFUNDED") pushEvent(state, "EscrowRefunded", `#${e.id} fully refunded`);
}

function pushEvent(state: SimState, name: string, detail: string) {
  state.events.push({ id: state.nextEvent, at: state.now, name, detail });
  state.nextEvent += 1;
  if (state.events.length > 48) state.events.splice(0, state.events.length - 48);
}

function find(state: SimState, id: number): Escrow | undefined {
  return state.escrows.find((e) => e.id === id);
}

function must(state: SimState, id: number): Escrow {
  const e = find(state, id);
  if (!e) throw new Error("EscrowNotFound");
  return e;
}

function milestone(state: SimState, id: number, mid: number): Milestone {
  const m = must(state, id).milestones.find((item) => item.id === mid);
  if (!m) throw new Error("MilestoneNotFound");
  return m;
}

function clone(state: SimState): SimState {
  return structuredClone(state);
}

function ok(state: SimState): Result {
  return { ok: true, state };
}

function fail(error: string): Result {
  return { ok: false, error };
}

function unwrap(result: Result): SimState {
  if (!result.ok) throw new Error(result.error);
  return result.state;
}

function byteLength(value: string): number {
  return new TextEncoder().encode(value).length;
}
