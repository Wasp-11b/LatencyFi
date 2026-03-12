# LatencyFi

LatencyFi is a Stacks blockchain protocol for tracking and funding edge-compute infrastructure buildout, 5G densification, and low-latency network capital expenditure. Verified infrastructure operators register projects, raise STX investment, report performance metrics, and unlock capital through milestone-based fund releases — all governed by a staker-driven proposal system.

---

## Features

- **Infrastructure project registry** — Create and manage projects across five infrastructure types: edge compute, 5G small cell, 5G macro, fiber backhaul, and network switching.
- **Milestone-gated fund release** — Operators define milestones with basis-point-denominated release amounts; funds transfer to operators only upon owner approval.
- **Investor funding and refunds** — Any address can invest STX into active projects and claim refunds if a project is cancelled.
- **Performance reporting** — Operators submit on-chain latency and uptime reports; the contract tracks whether projects meet their declared latency targets.
- **Governance** — Stakers create and vote on proposals (e.g., changing the protocol fee); passing proposals are executed by the contract owner.
- **Protocol treasury** — A configurable basis-point fee is collected on each investment and held in a treasury withdrawable by the owner.
- **Operator reputation** — The owner verifies operators and assigns reputation scores on a 0–1000 scale.

---

## Contract Functions

### Operator Management

| Function | Parameters | Description |
|---|---|---|
| `register-operator` | `name: string-ascii(80)` | Registers the caller as an infrastructure operator with a default reputation score of 500. |
| `verify-operator` | `operator: principal` | Owner-only. Marks an operator as verified, enabling them to create projects. |
| `set-reputation` | `operator: principal`, `score: uint` | Owner-only. Sets an operator's reputation score (0–1000). |
| `get-operator` | `operator: principal` | Returns operator registration details. |

---

### Project Lifecycle

| Function | Parameters | Description |
|---|---|---|
| `create-project` | `name`, `description`, `infra-type`, `region`, `total-capex`, `latency-target`, `coverage-sqkm` | Creates a new infrastructure project in `PROPOSED` status. Caller must be a verified operator. `infra-type` must be 1–5. `total-capex` is in micro-STX. |
| `activate-project` | `project-id: uint` | Owner-only. Moves a project from `PROPOSED` to `ACTIVE`. |
| `pause-project` | `project-id: uint` | Owner or project operator. Pauses an active project. |
| `resume-project` | `project-id: uint` | Owner or project operator. Resumes a paused project. |
| `complete-project` | `project-id: uint` | Owner-only. Marks an active project as completed. |
| `cancel-project` | `project-id: uint` | Owner-only. Cancels a proposed, active, or paused project, enabling investor refunds. |
| `get-project` | `project-id: uint` | Returns full project details. |
| `get-project-count` | — | Returns the total number of projects created. |

**Project status codes:** `PROPOSED (1)`, `ACTIVE (2)`, `PAUSED (3)`, `COMPLETED (4)`, `CANCELLED (5)`

**Infrastructure type codes:** `EDGE-COMPUTE (1)`, `5G-SMALL-CELL (2)`, `5G-MACRO (3)`, `FIBER-BACKHAUL (4)`, `NETWORK-SWITCH (5)`

---

### Investment and Funding

| Function | Parameters | Description |
|---|---|---|
| `invest` | `project-id: uint`, `amount: uint` | Transfers `amount` micro-STX from the caller to the contract. A protocol fee (default 0.5%) is deducted and credited to the treasury; the net amount is credited to the investor's balance. Project must be `ACTIVE`. |
| `refund` | `project-id: uint` | Returns the caller's full investment balance for a cancelled project. |
| `get-investment` | `project-id: uint`, `investor: principal` | Returns the investor's net balance for a project. |

---

### Milestones

| Function | Parameters | Description |
|---|---|---|
| `add-milestone` | `project-id`, `title`, `description`, `release-bps`, `due-block` | Project operator adds a milestone. `release-bps` defines what fraction of `total-capex` is released on approval (in basis points, 1–10000). `due-block` must be in the future. |
| `submit-milestone` | `milestone-id: uint` | Project operator submits a pending milestone for review. The current block must be at or past `due-block`. |
| `approve-milestone` | `milestone-id: uint` | Owner-only. Approves a milestone under review and transfers the calculated release amount to the operator. Capped at available funded balance. |
| `reject-milestone` | `milestone-id: uint` | Owner-only. Rejects a milestone under review. No funds are transferred. |
| `get-milestone` | `milestone-id: uint` | Returns milestone details. |
| `get-milestone-count` | — | Returns total milestones created across all projects. |
| `get-project-milestone-count` | `project-id: uint` | Returns the number of milestones for a specific project. |

**Milestone status codes:** `PENDING (1)`, `IN-REVIEW (2)`, `APPROVED (3)`, `REJECTED (4)`

---

### Performance Reporting

| Function | Parameters | Description |
|---|---|---|
| `submit-performance-report` | `project-id`, `actual-latency-ms`, `uptime-bps`, `nodes-online`, `notes` | Project operator submits a performance snapshot. `uptime-bps` is basis points (10000 = 100%). Project must be `ACTIVE`. |
| `get-performance-report` | `project-id: uint`, `report-index: uint` | Returns a specific performance report by project and index. |
| `get-report-count` | `project-id: uint` | Returns the number of reports submitted for a project. |
| `meets-latency-target` | `project-id: uint` | Returns `true` if the most recent report's actual latency is at or below the project's declared target. |

---

### Governance — Staking

| Function | Parameters | Description |
|---|---|---|
| `stake` | `amount: uint`, `lock-blocks: uint` | Locks `amount` micro-STX in the contract for `lock-blocks` blocks. Staked balance determines voting weight. |
| `unstake` | `amount: uint` | Withdraws `amount` from the caller's stake after the lock period expires. |
| `get-stake` | `staker: principal` | Returns stake details including amount and lock expiry. |
| `get-total-staked` | — | Returns total micro-STX currently staked in the protocol. |

---

### Governance — Proposals

| Function | Parameters | Description |
|---|---|---|
| `create-proposal` | `title`, `description`, `action-type`, `param-uint`, `param-principal` | Creates a governance proposal. Caller must have staked STX. Voting period is approximately 10 days (1440 blocks). Currently supported `action-type`: `"set-fee-bps"`. |
| `cast-vote` | `proposal-id: uint`, `support: bool` | Casts a vote weighted by the caller's stake. Each address may vote once per proposal. |
| `execute-proposal` | `proposal-id: uint` | Owner-only. Executes a proposal after the voting period ends, provided votes-for exceeds votes-against and quorum (10% of total stake) is met. |
| `get-proposal` | `proposal-id: uint` | Returns proposal details including vote tallies. |
| `get-proposal-count` | — | Returns the total number of proposals created. |
| `get-vote` | `proposal-id: uint`, `voter: principal` | Returns a voter's recorded vote and weight for a proposal. |

---

### Protocol Administration

| Function | Parameters | Description |
|---|---|---|
| `withdraw-fees` | `recipient: principal`, `amount: uint` | Owner-only. Transfers accumulated protocol fees from the treasury to the specified address. |
| `get-protocol-fee-bps` | — | Returns the current protocol fee in basis points. Default is 50 (0.5%). |
| `get-treasury-balance` | — | Returns the current treasury balance in micro-STX. |

---

### Analytics

| Function | Parameters | Description |
|---|---|---|
| `get-project-funding-summary` | `project-id: uint` | Returns total capex, funded amount, released amount, remaining locked amount, and percentage funded and released (all in basis points). |
| `get-latency-performance` | `project-id: uint` | Returns the latency target, most recent actual latency, an on-target boolean, uptime in basis points, and nodes online from the latest performance report. |

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| u100 | `ERR-NOT-OWNER` | Caller is not the contract owner. |
| u101 | `ERR-NOT-FOUND` | Requested resource does not exist. |
| u102 | `ERR-ALREADY-EXISTS` | Resource already registered. |
| u103 | `ERR-UNAUTHORIZED` | Caller lacks required permission. |
| u104 | `ERR-INVALID-AMOUNT` | Amount is zero or otherwise invalid. |
| u105 | `ERR-INVALID-STATUS` | Operation not allowed in the current status. |
| u106 | `ERR-INVALID-PARAMS` | One or more parameters failed validation. |
| u107 | `ERR-MILESTONE-NOT-DUE` | Milestone due block has not been reached. |
| u108 | `ERR-PROJECT-CLOSED` | Project is completed or cancelled. |
| u109 | `ERR-INSUFFICIENT-FUNDS` | Insufficient balance for the requested operation. |
| u110 | `ERR-ALREADY-VOTED` | Caller has already voted on this proposal. |
| u111 | `ERR-VOTING-CLOSED` | Voting period has ended or not yet applicable. |

---

## Installation

**Prerequisites**

- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- [Node.js](https://nodejs.org/) 18+ (optional, for integration tests)

**Clone and initialize**

```bash
git clone https://github.com/your-org/latencyfi
cd latencyfi
clarinet check
```

**Run tests**

```bash
clarinet test
```

**Start a local console session**

```bash
clarinet console
```

---

## Deployment

### Testnet

1. Configure your deployer wallet in `settings/Testnet.toml`.
2. Fund the wallet with testnet STX from the [Stacks faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).
3. Deploy the contract:

```bash
clarinet deployments apply --testnet
```

4. Verify deployment on the [Stacks Testnet Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet

1. Configure your deployer wallet in `settings/Mainnet.toml`. Use a hardware wallet or a secured key management solution.
2. Review `protocol-fee-bps` and `PROPOSAL-QUORUM` constants before deploying; these values are set at compile time.
3. Deploy:

```bash
clarinet deployments apply --mainnet
```

4. Call `verify-operator` for each trusted infrastructure operator address before any projects go live.
5. Announce the contract address and ABI to participants so front-end integrations and governance tools can connect.

---

## Project Configuration Reference

The `Clarinet.toml` entry for this contract should declare:

```toml
[contracts.latency-fi]
path = "contracts/latency-fi.clar"
clarity_version = 2
epoch = "3.0"
```

---

## License

MIT