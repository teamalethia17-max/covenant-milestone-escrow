# Covenant

Non-custodial milestone escrow. Educational prototype. **Not audited. Not for real funds.**

The contract and Foundry suite live in [protocol/](protocol/). The desk in this repository is a local rule mirror for the same state machine. It does not connect a wallet and it does not move assets.

```bash
cd protocol
forge build
forge test
```

From the repository root, the desk runs with:

```bash
npm install
npm run dev
```

Read [protocol/README.md](protocol/README.md) for the lifecycle, roles, threat model, and the exact test commands.
