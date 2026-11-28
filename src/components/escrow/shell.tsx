import { Link } from "@tanstack/react-router";
import type { ReactNode } from "react";

const LINKS = [
  { to: "/", label: "Brief" },
  { to: "/desk", label: "Desk" },
  { to: "/rules", label: "Rules" },
  { to: "/source", label: "Contract" },
] as const;

export function Shell({ children }: { children: ReactNode }) {
  return (
    <div className="flex min-h-screen flex-col">
      <header className="border-b border-line bg-surface">
        <div className="mx-auto flex max-w-5xl flex-wrap items-center gap-x-6 gap-y-1 px-5 py-3">
          <Link to="/" className="mr-auto flex min-h-11 items-baseline gap-2">
            <span className="font-serif text-xl font-medium tracking-tight">Covenant</span>
            <span className="font-mono text-xs tracking-widest text-muted uppercase">Escrow</span>
          </Link>
          <nav className="flex items-center gap-4">
            {LINKS.map((link) => (
              <Link
                key={link.to}
                to={link.to}
                activeOptions={{ exact: true }}
                className="inline-flex min-h-11 items-center text-sm text-muted"
                activeProps={{ className: "inline-flex min-h-11 items-center text-sm text-ink" }}
              >
                {link.label}
              </Link>
            ))}
          </nav>
        </div>
      </header>
      <div className="border-b border-line bg-paper-2">
        <p className="mx-auto max-w-5xl px-5 py-2 text-sm text-ink">
          Educational prototype. Test accounts and a mock token only. Not audited. Not for real funds.
        </p>
      </div>
      <main className="mx-auto w-full max-w-5xl flex-1 px-5 py-8">{children}</main>
    </div>
  );
}
