import { useState, type FormEvent } from "react";
import {
  PARTIES,
  UNIT,
  approveMilestone,
  cancel,
  claimAfterReviewTimeout,
  createEscrow,
  formatUnits,
  formatWhen,
  fund,
  raiseDispute,
  refundUnsubmitted,
  remaining,
  resolveDispute,
  shortAddress,
  submitMilestone,
  waiveMilestone,
  type Milestone,
  type PartyId,
  type Result,
  type SimState,
} from "@/lib/sim/engine";
import { useDesk } from "@/lib/sim/store";
import type { Escrow } from "@/lib/sim/engine";

const ERRORS: Record<string, string> = {
  NotPayer: "Only the payer can do that.",
  NotRecipient: "Only the recipient can do that.",
  NotResolver: "Only the named resolver can settle a dispute.",
  NotParty: "Only the payer or the recipient can raise a dispute.",
  InvalidState: "The escrow is not in a state that allows this.",
  InvalidMilestoneState: "That milestone cannot take this step.",
  DeadlinePassed: "The deadline has passed, so this cannot be submitted.",
  DeadlineNotReached: "A pending milestone can be refunded only after the deadline.",
  ReviewPeriodNotElapsed: "The review window is still open.",
  InsufficientBalance: "Ada’s mock balance cannot cover this deposit.",
  NoMilestones: "Add at least one milestone.",
  EmptyDescription: "Every milestone needs a description.",
  DescriptionTooLong: "Descriptions are capped at 256 bytes.",
  ZeroMilestoneAmount: "Each milestone needs a positive whole amount.",
  InvalidReviewPeriod: "The review window is out of bounds.",
  DeadlineNotFuture: "The deadline has to be in the future.",
  TooManyMilestones: "The contract caps an escrow at 32 milestones.",
};

const inputClass =
  "min-h-11 w-full rounded-md border border-line bg-paper px-3 text-sm text-ink outline-none focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pine";

export function DeskView() {
  const actor = useDesk((s) => s.actor);
  const setActor = useDesk((s) => s.setActor);
  const escrows = useDesk((s) => s.escrows);
  const selectedId = useDesk((s) => s.selectedId);
  const select = useDesk((s) => s.select);
  const balances = useDesk((s) => s.balances);
  const now = useDesk((s) => s.now);
  const events = useDesk((s) => s.events);
  const error = useDesk((s) => s.error);
  const contractBalance = useDesk((s) => s.contractBalance);
  const apply = useDesk((s) => s.apply);
  const advance = useDesk((s) => s.advance);
  const reset = useDesk((s) => s.reset);

  const selected = escrows.find((e) => e.id === selectedId) ?? escrows[0];
  const matched = escrows.reduce((sum, escrow) => sum + remaining(escrow), 0) === contractBalance;

  return (
    <div className="grid gap-8">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <p className="font-mono text-xs tracking-widest text-muted uppercase">Local rule mirror</p>
          <h1 className="mt-2 font-serif text-4xl font-medium">Desk</h1>
          <p className="mt-2 max-w-xl text-sm text-muted">
            Three Anvil test accounts. Ada is the payer, Northline the recipient, Quill the resolver. Nothing here is
            signed or broadcast.
          </p>
        </div>
        <button
          type="button"
          onClick={reset}
          className="inline-flex min-h-11 items-center rounded-md border border-line bg-surface px-4 text-sm"
        >
          Reset example
        </button>
      </header>

      <section className="grid gap-3 sm:grid-cols-3">
        {(Object.keys(PARTIES) as PartyId[]).map((id) => {
          const party = PARTIES[id];
          const active = actor === id;
          return (
            <button
              key={id}
              type="button"
              onClick={() => setActor(id)}
              aria-pressed={active}
              className={
                active
                  ? "rounded-lg border border-pine bg-pine px-4 py-3 text-left text-pine-ink"
                  : "rounded-lg border border-line bg-surface px-4 py-3 text-left"
              }
            >
              <span className="block text-sm font-medium">{party.name}</span>
              <span className={active ? "block text-xs opacity-80" : "block text-xs text-muted"}>
                {party.role} · {shortAddress(party.address)}
              </span>
              <span className="mt-2 block font-mono text-sm tabular-nums">{formatUnits(balances[id])} mUSD</span>
            </button>
          );
        })}
      </section>

      <section className="flex flex-wrap items-center gap-3 rounded-lg border border-line bg-surface px-4 py-3">
        <div className="mr-auto">
          <p className="font-mono text-xs tracking-widest text-muted uppercase">Simulated block time</p>
          <p className="font-mono text-sm tabular-nums">{formatWhen(now)} UTC</p>
        </div>
        <button type="button" className={ghostBtn} onClick={() => advance(86_400)}>
          +1 day
        </button>
        <button type="button" className={ghostBtn} onClick={() => advance(7 * 86_400)}>
          +7 days
        </button>
        <p className="w-full text-sm text-muted sm:w-auto">
          Contract holds {formatUnits(contractBalance)} mUSD
          {matched ? " · books match" : " · books diverged"}
        </p>
      </section>

      {error ? (
        <p className="rounded-md border border-rust bg-rust-soft px-4 py-3 text-sm text-rust" role="alert">
          <span className="font-mono">{error}</span>
          {ERRORS[error] ? ` — ${ERRORS[error]}` : ""}
        </p>
      ) : null}

      <div className="grid items-start gap-6 lg:grid-cols-[16rem_minmax(0,1fr)]">
        <div className="grid gap-3">
          <EscrowList escrows={escrows} selectedId={selected?.id ?? 0} onSelect={select} />
          <CreateForm />
        </div>
        {selected ? <EscrowDetail escrow={selected} now={now} actor={actor} apply={apply} advance={advance} /> : null}
      </div>

      <section>
        <h2 className="font-serif text-xl font-medium">Events</h2>
        <ol className="mt-3 divide-y divide-line rounded-lg border border-line bg-surface">
          {[...events].reverse().slice(0, 8).map((event) => (
            <li key={event.id} className="grid gap-1 px-4 py-3 sm:grid-cols-[9rem_11rem_minmax(0,1fr)] sm:items-baseline">
              <span className="font-mono text-xs text-muted tabular-nums">{formatWhen(event.at)}</span>
              <span className="font-mono text-xs">{event.name}</span>
              <span className="text-sm text-muted">{event.detail}</span>
            </li>
          ))}
        </ol>
      </section>
    </div>
  );
}

const ghostBtn =
  "inline-flex min-h-11 items-center rounded-md border border-line bg-paper px-3 text-sm";
const primaryBtn =
  "inline-flex min-h-11 items-center justify-center rounded-md bg-pine px-3 text-sm font-medium text-pine-ink disabled:cursor-not-allowed disabled:opacity-40";
const quietBtn =
  "inline-flex min-h-11 items-center justify-center rounded-md border border-line bg-surface px-3 text-sm disabled:cursor-not-allowed disabled:opacity-40";
const rustBtn =
  "inline-flex min-h-11 items-center justify-center rounded-md border border-rust bg-surface px-3 text-sm text-rust disabled:cursor-not-allowed disabled:opacity-40";

function EscrowList({
  escrows,
  selectedId,
  onSelect,
}: {
  escrows: Escrow[];
  selectedId: number;
  onSelect: (id: number) => void;
}) {
  return (
    <ul className="grid gap-2">
      {escrows.map((e) => {
        const active = e.id === selectedId;
        return (
          <li key={e.id}>
            <button
              type="button"
              onClick={() => onSelect(e.id)}
              aria-pressed={active}
              className={
                active
                  ? "w-full rounded-lg border border-pine bg-surface px-3 py-3 text-left"
                  : "w-full rounded-lg border border-line bg-surface px-3 py-3 text-left"
              }
            >
              <span className="flex items-baseline justify-between gap-2">
                <span className="font-medium">{e.label}</span>
                <span className="font-mono text-xs text-muted">#{e.id}</span>
              </span>
              <span className="mt-1 flex items-baseline justify-between gap-2 text-sm text-muted">
                <span className="font-mono text-xs">{e.status}</span>
                <span className="font-mono tabular-nums">{formatUnits(e.totalAmount)}</span>
              </span>
            </button>
          </li>
        );
      })}
    </ul>
  );
}

function EscrowDetail({
  escrow,
  now,
  actor,
  apply,
  advance,
}: {
  escrow: Escrow;
  now: number;
  actor: PartyId;
  apply: (fn: (state: SimState, actor: PartyId) => Result) => void;
  advance: (seconds: number) => void;
}) {
  const left = remaining(escrow);
  const reviewLeft = escrow.milestones
    .filter((m) => m.status === "SUBMITTED")
    .map((m) => m.submittedAt + escrow.reviewPeriod - now);
  const nearestReview = reviewLeft.length ? Math.min(...reviewLeft) : null;

  return (
    <article className="rounded-lg border border-line bg-surface p-4 sm:p-5">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <p className="text-xs text-muted">Off-chain label · not stored in the contract</p>
          <h2 className="font-serif text-2xl font-medium">{escrow.label}</h2>
          <p className="mt-1 font-mono text-xs text-muted">{escrow.status}</p>
        </div>
        {escrow.status === "CREATED" ? (
          <div className="flex flex-wrap gap-2">
            <button type="button" className={primaryBtn} onClick={() => apply((s, a) => fund(s, a, escrow.id))}>
              Fund {formatUnits(escrow.totalAmount)}
            </button>
            <button type="button" className={quietBtn} onClick={() => apply((s, a) => cancel(s, a, escrow.id))}>
              Cancel draft
            </button>
          </div>
        ) : null}
      </div>

      <dl className="mt-5 grid grid-cols-2 gap-3 sm:grid-cols-4">
        <Mini k="Deposited" v={formatUnits(escrow.totalDeposited)} />
        <Mini k="Released" v={formatUnits(escrow.totalReleased)} />
        <Mini k="Refunded" v={formatUnits(escrow.totalRefunded)} />
        <Mini k="Remaining" v={formatUnits(left)} />
      </dl>
      <p className="mt-3 font-mono text-xs text-muted tabular-nums">
        {formatUnits(escrow.totalDeposited)} = {formatUnits(escrow.totalReleased)} + {formatUnits(escrow.totalRefunded)} +{" "}
        {formatUnits(left)}
      </p>
      <p className="mt-2 text-sm text-muted">
        Deadline {formatWhen(escrow.deadline)} UTC · review {reviewText(escrow.reviewPeriod)}
      </p>
      {nearestReview !== null && nearestReview > 0 ? (
        <button type="button" className={`${quietBtn} mt-3`} onClick={() => advance(nearestReview)}>
          Advance to review end
        </button>
      ) : null}

      <ul className="mt-5 grid gap-3">
        {escrow.milestones.map((m) => (
          <MilestoneCard key={m.id} escrow={escrow} milestone={m} now={now} actor={actor} apply={apply} />
        ))}
      </ul>
    </article>
  );
}

function MilestoneCard({
  escrow,
  milestone,
  now,
  actor,
  apply,
}: {
  escrow: Escrow;
  milestone: Milestone;
  now: number;
  actor: PartyId;
  apply: (fn: (state: SimState, actor: PartyId) => Result) => void;
}) {
  const id = escrow.id;
  const mid = milestone.id;
  const readyAt = milestone.submittedAt ? milestone.submittedAt + escrow.reviewPeriod : 0;
  const reviewWait = milestone.status === "SUBMITTED" ? readyAt - now : 0;

  return (
    <li className="rounded-md border border-line bg-paper p-3">
      <div className="flex items-baseline justify-between gap-3">
        <h3 className="font-medium">
          {milestone.id}. {milestone.description}
        </h3>
        <p className="font-mono text-sm tabular-nums">{formatUnits(milestone.amount)}</p>
      </div>
      <p className="mt-1 font-mono text-xs text-muted">{milestone.status}</p>
      {milestone.status === "SUBMITTED" ? (
        <p className="mt-1 text-sm text-muted">
          {reviewWait > 0 ? `Review ends in ${span(reviewWait)}` : "Review window has elapsed"}
        </p>
      ) : null}
      {milestone.approvedAt ? (
        <p className="mt-1 text-sm text-muted">Payer approved {formatWhen(milestone.approvedAt)} UTC</p>
      ) : null}
      <div className="mt-3 flex flex-wrap gap-2">
        {buttons(escrow, milestone, actor, now).map((button) => (
          <button
            key={button.label}
            type="button"
            disabled={button.disabled}
            title={button.disabled ? button.hint : undefined}
            className={button.tone === "rust" ? rustBtn : button.tone === "primary" ? primaryBtn : quietBtn}
            onClick={() => apply((s, a) => button.run(s, a, id, mid))}
          >
            {button.label}
          </button>
        ))}
      </div>
    </li>
  );
}

type Btn = {
  label: string;
  tone: "primary" | "quiet" | "rust";
  disabled: boolean;
  hint: string;
  run: (
    state: Parameters<typeof submitMilestone>[0],
    actor: PartyId,
    id: number,
    mid: number,
  ) => ReturnType<typeof submitMilestone>;
};

function buttons(escrow: Escrow, m: Milestone, actor: PartyId, now: number): Btn[] {
  const funded = escrow.status !== "CREATED" && escrow.status !== "CANCELLED";
  if (!funded || m.status === "RELEASED" || m.status === "REFUNDED") return [];
  if (escrow.status === "COMPLETED" || escrow.status === "REFUNDED" || escrow.status === "CANCELLED") return [];

  if (m.status === "PENDING") {
    return [
      {
        label: "Submit",
        tone: "primary",
        disabled: actor !== "recipient" || now > escrow.deadline,
        hint: actor !== "recipient" ? "Only the recipient can submit." : "The deadline has passed.",
        run: (s, a, id, mid) => submitMilestone(s, a, id, mid),
      },
      {
        label: "Waive",
        tone: "quiet",
        disabled: actor !== "recipient",
        hint: "Only the recipient can waive.",
        run: (s, a, id, mid) => waiveMilestone(s, a, id, mid),
      },
      {
        label: "Refund unsubmitted",
        tone: "quiet",
        disabled: now <= escrow.deadline,
        hint: "Opens the second after the deadline.",
        run: (s, a, id, mid) => refundUnsubmitted(s, a, id, mid),
      },
    ];
  }

  if (m.status === "SUBMITTED") {
    const open = now >= m.submittedAt + escrow.reviewPeriod;
    return [
      {
        label: "Approve",
        tone: "primary",
        disabled: actor !== "payer",
        hint: "Only the payer can approve.",
        run: (s, a, id, mid) => approveMilestone(s, a, id, mid),
      },
      {
        label: "Dispute",
        tone: "rust",
        disabled: actor !== "payer" && actor !== "recipient",
        hint: "Only a party can dispute.",
        run: (s, a, id, mid) => raiseDispute(s, a, id, mid),
      },
      {
        label: "Release after review",
        tone: "quiet",
        disabled: !open,
        hint: "The review window is still open.",
        run: (s, a, id, mid) => claimAfterReviewTimeout(s, a, id, mid),
      },
    ];
  }

  return [
    {
      label: "Pay recipient",
      tone: "primary",
      disabled: actor !== "resolver",
      hint: "Only Quill can resolve this.",
      run: (s, a, id, mid) => resolveDispute(s, a, id, mid, true),
    },
    {
      label: "Refund payer",
      tone: "rust",
      disabled: actor !== "resolver",
      hint: "Only Quill can resolve this.",
      run: (s, a, id, mid) => resolveDispute(s, a, id, mid, false),
    },
  ];
}

function CreateForm() {
  const apply = useDesk((s) => s.apply);
  const select = useDesk((s) => s.select);
  const now = useDesk((s) => s.now);
  const [open, setOpen] = useState(false);
  const [label, setLabel] = useState("");
  const [rows, setRows] = useState([{ description: "", amount: "" }]);
  const [days, setDays] = useState("30");
  const [review, setReview] = useState(String(7 * 86_400));
  const [formError, setFormError] = useState<string | null>(null);

  function submit(event: FormEvent) {
    event.preventDefault();
    const descriptions = rows.map((r) => r.description);
    const amounts = rows.map((r) => {
      const whole = Number(r.amount);
      if (!Number.isInteger(whole) || whole <= 0) return 0;
      return whole * UNIT;
    });
    const deadlineDays = Number(days);
    const reviewPeriod = Number(review);
    const result = createEscrow(
      {
        now,
        balances: useDesk.getState().balances,
        contractBalance: useDesk.getState().contractBalance,
        escrows: useDesk.getState().escrows,
        events: useDesk.getState().events,
        nextEvent: useDesk.getState().nextEvent,
      },
      useDesk.getState().actor,
      {
        label,
        descriptions,
        amounts,
        deadline: now + deadlineDays * 86_400,
        reviewPeriod,
      },
    );
    if (!result.ok) {
      setFormError(ERRORS[result.error] ?? result.error);
      return;
    }
    const id = result.state.escrows.at(-1)?.id ?? 1;
    apply(() => result);
    select(id);
    setFormError(null);
    setOpen(false);
    setLabel("");
    setRows([{ description: "", amount: "" }]);
  }

  if (!open) {
    return (
      <button type="button" className={primaryBtn} onClick={() => setOpen(true)}>
        New escrow
      </button>
    );
  }

  const total = rows.reduce((sum, row) => sum + (Number.isInteger(Number(row.amount)) ? Number(row.amount) : 0), 0);

  return (
    <form onSubmit={submit} className="grid gap-3 rounded-lg border border-line bg-surface p-3">
      <label className="grid gap-1 text-sm">
        Off-chain label
        <input className={inputClass} value={label} onChange={(e) => setLabel(e.target.value)} placeholder="Harbor site" />
      </label>
      {rows.map((row, index) => (
        <div key={index} className="grid gap-2 sm:grid-cols-[minmax(0,1fr)_7rem]">
          <label className="grid gap-1 text-sm">
            Description
            <input
              className={inputClass}
              value={row.description}
              onChange={(e) => setRows(rows.map((r, i) => (i === index ? { ...r, description: e.target.value } : r)))}
              required
            />
          </label>
          <label className="grid gap-1 text-sm">
            mUSD
            <input
              className={inputClass}
              inputMode="numeric"
              value={row.amount}
              onChange={(e) => setRows(rows.map((r, i) => (i === index ? { ...r, amount: e.target.value } : r)))}
              required
            />
          </label>
        </div>
      ))}
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          className={quietBtn}
          onClick={() => setRows([...rows, { description: "", amount: "" }])}
          disabled={rows.length >= 32}
        >
          Add milestone
        </button>
        {rows.length > 1 ? (
          <button type="button" className={quietBtn} onClick={() => setRows(rows.slice(0, -1))}>
            Remove last
          </button>
        ) : null}
      </div>
      <label className="grid gap-1 text-sm">
        Deadline
        <select className={inputClass} value={days} onChange={(e) => setDays(e.target.value)}>
          <option value="14">14 days</option>
          <option value="30">30 days</option>
          <option value="90">90 days</option>
        </select>
      </label>
      <label className="grid gap-1 text-sm">
        Review window
        <select className={inputClass} value={review} onChange={(e) => setReview(e.target.value)}>
          <option value={String(7 * 86_400)}>7 days</option>
          <option value="60">60 seconds</option>
        </select>
      </label>
      <p className="font-mono text-xs text-muted tabular-nums">Total {total.toLocaleString("en-US")} mUSD</p>
      {formError ? <p className="text-sm text-rust">{formError}</p> : null}
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={primaryBtn}>
          Create draft
        </button>
        <button type="button" className={quietBtn} onClick={() => setOpen(false)}>
          Close
        </button>
      </div>
    </form>
  );
}

function Mini({ k, v }: { k: string; v: string }) {
  return (
    <div>
      <dt className="text-xs text-muted">{k}</dt>
      <dd className="font-mono text-sm tabular-nums">{v}</dd>
    </div>
  );
}

function reviewText(seconds: number): string {
  if (seconds < 86_400) return `${seconds} seconds`;
  return `${Math.round(seconds / 86_400)} days`;
}

function span(seconds: number): string {
  if (seconds <= 0) return "now";
  const days = Math.floor(seconds / 86_400);
  const hours = Math.floor((seconds % 86_400) / 3600);
  if (days > 0) return `${days}d ${hours}h`;
  const mins = Math.ceil((seconds % 3600) / 60);
  if (hours > 0) return `${hours}h ${mins}m`;
  return `${Math.max(1, mins)}m`;
}
