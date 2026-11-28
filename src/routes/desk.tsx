import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useState } from "react";
import { DeskView } from "@/components/escrow/desk-view";
import { Shell } from "@/components/escrow/shell";
import { useDesk } from "@/lib/sim/store";

export const Route = createFileRoute("/desk")({ component: DeskPage });

function DeskPage() {
  const [ready, setReady] = useState(false);

  useEffect(() => {
    let cancel = false;
    void Promise.resolve(useDesk.persist.rehydrate()).then(() => {
      if (!cancel) setReady(true);
    });
    return () => {
      cancel = true;
    };
  }, []);

  return (
    <Shell>
      {ready ? <DeskView /> : <p className="text-muted">Opening the local desk…</p>}
    </Shell>
  );
}
