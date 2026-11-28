import { create } from "zustand";
import { persist } from "zustand/middleware";
import {
  advanceTime,
  type PartyId,
  type Result,
  type SimState,
  exampleState,
} from "./engine";

type DeskState = SimState & {
  actor: PartyId;
  selectedId: number;
  error: string | null;
  setActor: (actor: PartyId) => void;
  select: (id: number) => void;
  apply: (fn: (state: SimState, actor: PartyId) => Result) => void;
  advance: (seconds: number) => void;
  reset: () => void;
};

const seed = exampleState();

function dataOf(state: DeskState): SimState {
  return {
    now: state.now,
    balances: state.balances,
    contractBalance: state.contractBalance,
    escrows: state.escrows,
    events: state.events,
    nextEvent: state.nextEvent,
  };
}

export const useDesk = create<DeskState>()(
  persist(
    (set, get) => ({
      ...seed,
      actor: "payer",
      selectedId: 1,
      error: null,
      setActor: (actor) => set({ actor, error: null }),
      select: (id) => set({ selectedId: id, error: null }),
      apply: (fn) => {
        const current = get();
        const result = fn(dataOf(current), current.actor);
        if (!result.ok) {
          set({ error: result.error });
          return;
        }
        set({ ...result.state, error: null });
      },
      advance: (seconds) => {
        const next = advanceTime(dataOf(get()), seconds);
        set({ ...next, error: null });
      },
      reset: () => set({ ...exampleState(), actor: "payer", selectedId: 1, error: null }),
    }),
    {
      name: "covenant-desk-v1",
      skipHydration: true,
      partialize: (state) => ({
        now: state.now,
        balances: state.balances,
        contractBalance: state.contractBalance,
        escrows: state.escrows,
        events: state.events,
        nextEvent: state.nextEvent,
        actor: state.actor,
        selectedId: state.selectedId,
      }),
    },
  ),
);
