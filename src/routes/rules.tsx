import { createFileRoute } from "@tanstack/react-router";
import { Shell } from "@/components/escrow/shell";

export const Route = createFileRoute("/rules")({ component: RulesPage });

const ROWS = [
  ["createEscrow", "Whoever calls it (Ada, on this desk)", "Fixes parties, token, total, milestones, clocks"],
  ["fund", "Payer", "Draft only. Pulls the exact total"],
  ["cancel", "Payer", "Draft only. Nothing has moved"],
  ["submitMilestone", "Recipient", "Pending, and not past the deadline"],
  ["approveMilestone", "Payer", "Submitted. Releases that tranche"],
  ["claimAfterReviewTimeout", "Anyone", "Submitted, review window elapsed. Pays the recipient"],
  ["raiseDispute", "Payer or recipient", "Submitted. Blocks approval and the timeout"],
  ["resolveDispute", "Named resolver", "Disputed only. Pay the recipient or refund the payer"],
  ["refundUnsubmitted", "Anyone", "Still pending, after the deadline. Pays the payer"],
  ["waiveMilestone", "Recipient", "Pending, any time after funding"],
];

export function RulesPage() {
  return (
    <Shell>
      <p className="font-mono text-xs tracking-widest text-muted uppercase">State machine</p>
      <h1 className="mt-2 font-serif text-4xl font-medium">Rules the desk is enforcing</h1>
      <p className="mt-3 max-w-2xl text-muted">
        The desk is a local mirror of <span className="font-mono text-ink">MilestoneEscrow</span>. It does not send a
        transaction. The same edges are what the Foundry tests lock.
      </p>

      <ol className="mt-8 grid gap-3 sm:grid-cols-2">
        <Step n="1" title="Created" body="Parameters are checked. Tokens stay in the payer’s balance." />
        <Step n="2" title="Active" body="The contract holds the total. Milestones start pending." />
        <Step n="3" title="Partial" body="At least one tranche is released and something is still open." />
        <Step n="4" title="Disputed" body="One disputed milestone dominates the escrow status. Siblings can still move." />
        <Step n="5" title="Complete" body="Every milestone is terminal and something was released. Balance is zero." />
        <Step n="6" title="Refunded" body="Every milestone was refunded. Nothing was released. Distinct from cancel." />
      </ol>

      <h2 className="mt-12 font-serif text-2xl font-medium">Who may call what</h2>
      <div className="mt-4 max-w-full overflow-x-auto rounded-lg border border-line">
        <table className="w-full min-w-[36rem] text-left text-sm">
          <thead className="bg-paper-2 font-mono text-xs tracking-wide text-muted uppercase">
            <tr>
              <th className="px-3 py-3 font-medium">Call</th>
              <th className="px-3 py-3 font-medium">Who</th>
              <th className="px-3 py-3 font-medium">When</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-line bg-surface">
            {ROWS.map((row) => (
              <tr key={row[0]}>
                <td className="px-3 py-3 font-mono text-xs">{row[0]}</td>
                <td className="px-3 py-3">{row[1]}</td>
                <td className="px-3 py-3 text-muted">{row[2]}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <h2 className="mt-12 font-serif text-2xl font-medium">Two clocks</h2>
      <div className="mt-4 grid gap-4 sm:grid-cols-2">
        <article className="rounded-lg border border-line bg-surface p-4">
          <h3 className="font-serif text-xl">Deadline</h3>
          <p className="mt-2 text-sm leading-relaxed text-muted">
            Last moment a pending milestone can be submitted. After that second, anyone may refund a milestone that
            was never submitted. Submitted work is not refunded just because the date passed.
          </p>
        </article>
        <article className="rounded-lg border border-line bg-surface p-4">
          <h3 className="font-serif text-xl">Review window</h3>
          <p className="mt-2 text-sm leading-relaxed text-muted">
            Starts at submission. The payer may approve or either party may dispute. When it ends, anyone may release
            that tranche to the recipient. A dispute opened in time blocks the timeout.
          </p>
        </article>
      </div>

      <h2 className="mt-12 font-serif text-2xl font-medium">Accounting</h2>
      <p className="mt-3 max-w-2xl font-mono text-sm leading-relaxed">
        deposited = released + refunded + remaining
      </p>
      <p className="mt-3 max-w-2xl text-sm leading-relaxed text-muted">
        Each milestone pays out once, in full. Fee-on-transfer tokens are rejected because the contract measures the
        balance change and reverts unless it matches the amount. There is no skim for tokens sent to the contract by
        mistake.
      </p>

      <h2 className="mt-12 font-serif text-2xl font-medium">Still unresolved</h2>
      <ul className="mt-4 max-w-2xl space-y-2 text-sm leading-relaxed text-muted">
        <li>No audit. Tests are not an audit.</li>
        <li>The resolver is trusted for disputed tranches, and a silent resolver freezes those funds.</li>
        <li>The token is trusted not to pause, rebase, or start taking a fee later.</li>
        <li>The contract does not know whether the work was actually done.</li>
      </ul>
    </Shell>
  );
}

function Step({ n, title, body }: { n: string; title: string; body: string }) {
  return (
    <li className="rounded-lg border border-line bg-surface p-4">
      <p className="font-mono text-xs text-muted">{n}</p>
      <h2 className="mt-1 font-serif text-xl font-medium">{title}</h2>
      <p className="mt-2 text-sm leading-relaxed text-muted">{body}</p>
    </li>
  );
}
