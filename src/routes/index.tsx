import type { ReactNode } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { Lock, Scale, Shield } from "lucide-react";
import { Shell } from "@/components/escrow/shell";

export const Route = createFileRoute("/")({ component: Home });

function Home() {
  return (
    <Shell>
      <section className="grid items-end gap-10 lg:grid-cols-[1.3fr_0.9fr]">
        <div>
          <p className="font-mono text-xs tracking-widest text-muted uppercase">Non-custodial escrow</p>
          <h1 className="mt-3 max-w-xl font-serif text-4xl leading-tight font-medium sm:text-5xl">
            Milestone payments without a custodian.
          </h1>
          <p className="mt-4 max-w-xl text-lg leading-relaxed text-muted">
            The payer locks a mock token in the contract. Each milestone releases only its own allocation, and only
            when a written rule says so. No owner can sweep the balance.
          </p>
          <div className="mt-6 flex flex-wrap gap-3">
            <Link
              to="/desk"
              className="inline-flex min-h-11 items-center rounded-md bg-pine px-4 text-sm font-medium text-pine-ink"
            >
              Open the desk
            </Link>
            <Link
              to="/rules"
              className="inline-flex min-h-11 items-center rounded-md border border-line bg-surface px-4 text-sm font-medium text-ink"
            >
              Read the rules
            </Link>
          </div>
        </div>
        <aside className="rounded-lg border border-line bg-surface p-5">
          <p className="font-mono text-xs tracking-widest text-muted uppercase">Harbor site · example</p>
          <dl className="mt-4 grid grid-cols-2 gap-4">
            <Stat k="Deposited" v="22,000" />
            <Stat k="Released" v="4,000" />
            <Stat k="Refunded" v="0" />
            <Stat k="Remaining" v="18,000" />
          </dl>
          <p className="mt-4 font-mono text-sm text-ink tabular-nums">22,000 = 4,000 + 0 + 18,000</p>
          <ul className="mt-4 divide-y divide-line border-y border-line text-sm">
            <Row name="Discovery" amount="4,000" state="Released" />
            <Row name="Build" amount="12,000" state="In review" />
            <Row name="Launch" amount="6,000" state="Pending" />
          </ul>
          <p className="mt-3 text-sm text-muted">mUSD units. The desk opens on this escrow.</p>
        </aside>
      </section>

      <section className="mt-14 grid gap-4 sm:grid-cols-3">
        <Role
          icon={<Shield className="size-5" aria-hidden />}
          title="Payer"
          body="Funds the escrow, approves submitted work, and may dispute inside the review window."
        />
        <Role
          icon={<Lock className="size-5" aria-hidden />}
          title="Recipient"
          body="Submits milestones, may waive one they will not deliver, and can dispute a submission."
        />
        <Role
          icon={<Scale className="size-5" aria-hidden />}
          title="Resolver"
          body="Named per escrow. May pay or refund a disputed tranche only. Cannot touch the rest."
        />
      </section>

      <section className="mt-14 max-w-3xl">
        <h2 className="font-serif text-2xl font-medium">What the contract refuses to be</h2>
        <ul className="mt-4 space-y-3 text-base leading-relaxed">
          <li className="border-l-2 border-pine pl-4">
            It is not a company account. Deposits sit in the contract, attributed per escrow.
          </li>
          <li className="border-l-2 border-pine pl-4">
            It does not judge the work. Quality is the payer’s call, or the resolver’s if someone disputes.
          </li>
          <li className="border-l-2 border-pine pl-4">
            It has no upgrade key and no withdraw-all. A donation sent to the contract is stuck on purpose.
          </li>
        </ul>
      </section>
    </Shell>
  );
}

function Stat({ k, v }: { k: string; v: string }) {
  return (
    <div>
      <dt className="text-sm text-muted">{k}</dt>
      <dd className="font-mono text-lg tabular-nums">{v}</dd>
    </div>
  );
}

function Row({ name, amount, state }: { name: string; amount: string; state: string }) {
  return (
    <li className="flex items-baseline justify-between gap-3 py-2">
      <span>{name}</span>
      <span className="font-mono text-sm tabular-nums text-muted">
        {amount} · {state}
      </span>
    </li>
  );
}

function Role({ icon, title, body }: { icon: ReactNode; title: string; body: string }) {
  return (
    <article className="rounded-lg border border-line bg-surface p-4">
      <div className="text-pine">{icon}</div>
      <h2 className="mt-3 font-serif text-xl font-medium">{title}</h2>
      <p className="mt-2 text-sm leading-relaxed text-muted">{body}</p>
    </article>
  );
}
