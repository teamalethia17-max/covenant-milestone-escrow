import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { Shell } from "@/components/escrow/shell";
import source from "../../protocol/src/MilestoneEscrow.sol?raw";

export const Route = createFileRoute("/source")({ component: SourcePage });

function SourcePage() {
  const [copied, setCopied] = useState(false);
  const lines = source.replace(/\n$/, "").split("\n");

  async function copy() {
    try {
      await navigator.clipboard.writeText(source);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1600);
    } catch {
      setCopied(false);
    }
  }

  return (
    <Shell>
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <p className="font-mono text-xs tracking-widest text-muted uppercase">Solidity 0.8.28</p>
          <h1 className="mt-2 font-serif text-4xl font-medium">MilestoneEscrow</h1>
          <p className="mt-3 max-w-2xl text-sm leading-relaxed text-muted">
            The contract under test. OpenZeppelin supplies safe transfers and the reentrancy guard. There is no
            owner. This page is a reading copy, not a deployment.
          </p>
        </div>
        <button
          type="button"
          onClick={() => void copy()}
          className="inline-flex min-h-11 items-center rounded-md border border-line bg-surface px-4 text-sm font-medium"
        >
          {copied ? "Copied" : "Copy source"}
        </button>
      </div>
      <div className="mt-6 max-h-[70vh] min-w-0 max-w-full overflow-auto rounded-lg border border-line bg-surface">
        <pre className="min-w-full p-4 font-mono text-xs leading-relaxed text-ink">
          {lines.map((line, i) => (
            <div key={i} className="flex gap-4">
              <span className="w-8 shrink-0 text-right text-muted tabular-nums select-none">{i + 1}</span>
              <code className="whitespace-pre">{line.length ? line : " "}</code>
            </div>
          ))}
        </pre>
      </div>
    </Shell>
  );
}
