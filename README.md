# NetZeroGov

A decentralized governance contract deployed on the Stacks blockchain that orchestrates community consensus on carbon budgets, green-energy transition milestones, and carbon offset strategies. Members stake STX to join the DAO, submit proposals, and vote on climate policy decisions. Passed proposals are executed on-chain, creating immutable records of enacted carbon budgets, transition milestones, and offset strategies.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Governance Parameters](#governance-parameters)
- [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Member Management](#member-management)
  - [Proposal Creation](#proposal-creation)
  - [Voting](#voting)
  - [Proposal Finalization and Execution](#proposal-finalization-and-execution)
  - [Milestone Achievement](#milestone-achievement)
  - [Offset Verification](#offset-verification)
  - [Admin Functions](#admin-functions)
  - [Read-Only Queries](#read-only-queries)
- [Proposal Lifecycle](#proposal-lifecycle)
- [Proposal Types](#proposal-types)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)

---

## Features

- **Stake-weighted governance** — Voting power is proportional to the amount of STX staked by each member. Members may increase their stake at any time to gain additional influence.
- **Carbon budget management** — Members propose and vote on annual CO2 emission limits. Enacted budgets are stored on-chain and indexed by calendar year.
- **Green-energy transition milestones** — Proposals define renewable energy percentage targets with on-chain deadlines. Members report achievement with supporting evidence URIs.
- **Carbon offset strategies** — Members propose offset strategies (e.g., reforestation, direct-air-capture) with CO2 targets and cost parameters. Progress is tracked through peer-submitted verifications.
- **Configurable governance parameters** — Voting period, quorum percentage, approval percentage, and minimum stake are all adjustable via governance proposals, requiring no contract redeployment.
- **Full proposal lifecycle** — Proposals move through Active, Passed/Rejected, and Executed/Canceled states with transparent on-chain vote tallies.
- **Permissionless finalization** — Any account may call `finalize-proposal` after the voting window closes, removing privileged dependencies for result recording.
- **Treasury custody** — Staked STX is held by the contract and returned in full when a member leaves the DAO.

---

## Architecture Overview

```
Members
  └── stake STX to join
  └── create proposals (budget / milestone / offset / param)
  └── cast stake-weighted votes

Proposals
  └── STATUS-ACTIVE   (voting open)
  └── STATUS-PASSED   (quorum met, yes > no)
  └── STATUS-REJECTED (quorum not met, or no >= yes)
  └── STATUS-EXECUTED (on-chain action taken)
  └── STATUS-CANCELED (owner canceled before close)

Enacted Records
  └── carbon-budgets        (indexed by year)
  └── milestones            (renewable % target + deadline)
  └── offset-strategies     (CO2 target + per-kg cost)
  └── governance parameters (voting-period, quorum-pct, etc.)
```

---

## Governance Parameters

| Parameter | Default | Description |
|---|---|---|
| `voting-period` | `1440` blocks (~10 days) | Number of blocks a proposal remains open for voting |
| `quorum-pct` | `20` | Percentage of total members required to participate for a vote to be valid |
| `approval-pct` | `51` | Reserved for future supermajority logic; currently simple majority (yes > no) is used |
| `min-stake` | `1,000,000` uSTX (1 STX) | Minimum STX required to join the DAO |

All parameters are updatable through a `PROPOSAL-TYPE-PARAM` governance proposal.

---

## Error Codes

| Constant | Code | Description |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller is not the contract owner |
| `ERR-ALREADY-MEMBER` | `u101` | Address has already joined the DAO |
| `ERR-NOT-MEMBER` | `u102` | Caller is not an active DAO member |
| `ERR-PROPOSAL-NOT-FOUND` | `u103` | No proposal exists with the given ID |
| `ERR-PROPOSAL-NOT-ACTIVE` | `u105` | Proposal is not in the required status |
| `ERR-ALREADY-VOTED` | `u106` | Caller has already voted on this proposal or submitted a verification |
| `ERR-VOTING-CLOSED` | `u107` | Voting window has passed |
| `ERR-VOTING-OPEN` | `u108` | Voting window has not yet closed |
| `ERR-INVALID-TYPE` | `u109` | Unrecognized proposal type or parameter name |
| `ERR-INVALID-VALUE` | `u110` | A numeric or string argument failed validation |
| `ERR-MILESTONE-NOT-FOUND` | `u111` | No milestone exists with the given ID |
| `ERR-OFFSET-NOT-FOUND` | `u112` | No offset strategy exists with the given ID |
| `ERR-ALREADY-FINALIZED` | `u113` | Record has already been finalized or canceled |
| `ERR-BUDGET-NOT-FOUND` | `u115` | No carbon budget exists with the given ID |

---

## Contract Functions

### Member Management

---

#### `join-dao`

```clarity
(define-public (join-dao))
```

Allows any principal to join the DAO by transferring the current `min-stake` amount in uSTX to the contract treasury. Membership is recorded at the current block height with the transferred amount as initial voting weight.

**Parameters:** None

**Returns:** `(ok uint)` — the amount of uSTX staked on success.

**Errors:**
- `ERR-ALREADY-MEMBER` — if the caller is already an active member.

---

#### `increase-stake`

```clarity
(define-public (increase-stake (additional uint)))
```

Transfers additional uSTX from the caller to the contract, increasing their voting weight proportionally. Can be called any number of times by an active member.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `additional` | `uint` | Amount of uSTX to add to the existing stake |

**Returns:** `(ok uint)` — the additional amount staked.

**Errors:**
- `ERR-NOT-MEMBER` — if the caller is not an active member.
- `ERR-INVALID-VALUE` — if `additional` is zero.

---

#### `leave-dao`

```clarity
(define-public (leave-dao))
```

Deactivates the caller's membership and refunds their entire staked balance. The member's `is-active` flag is set to `false` and their stake is zeroed before the STX transfer.

**Parameters:** None

**Returns:** `(ok uint)` — the amount of uSTX refunded.

**Errors:**
- `ERR-NOT-MEMBER` — if the caller is not an active member.

---

### Proposal Creation

All proposal creation functions require the caller to be an active DAO member. Each call mints a new proposal ID, sets `status` to `STATUS-ACTIVE`, and records a `voting-ends-at` block height equal to the current block plus the current `voting-period`.

---

#### `propose-carbon-budget`

```clarity
(define-public (propose-carbon-budget
    (title        (string-ascii 64))
    (description  (string-ascii 256))
    (year         uint)
    (co2-limit-kg uint)))
```

Creates a governance proposal to establish an annual CO2 emission limit. If passed and executed, the budget is stored in `carbon-budgets` and indexed by `year` in `active-budget-by-year`.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `title` | `string-ascii 64` | Short human-readable title |
| `description` | `string-ascii 256` | Detailed description of the budget |
| `year` | `uint` | Target calendar year for the budget |
| `co2-limit-kg` | `uint` | Maximum CO2 emissions in kilograms |

**Returns:** `(ok uint)` — the newly created proposal ID.

**Errors:**
- `ERR-NOT-MEMBER` — if the caller is not an active member.
- `ERR-INVALID-VALUE` — if `year` or `co2-limit-kg` is zero.

---

#### `propose-milestone`

```clarity
(define-public (propose-milestone
    (title           (string-ascii 64))
    (description     (string-ascii 256))
    (target-pct      uint)
    (deadline-blocks uint)))
```

Creates a governance proposal for a green-energy transition milestone. The deadline is calculated at execution time as `current-block + deadline-blocks`, making it relative to when the proposal is enacted rather than when it is created.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `title` | `string-ascii 64` | Short human-readable title |
| `description` | `string-ascii 256` | Detailed description of the milestone |
| `target-pct` | `uint` | Target renewable energy share as a whole-number percentage (0–100) |
| `deadline-blocks` | `uint` | Number of blocks from execution until the milestone deadline |

**Returns:** `(ok uint)` — the newly created proposal ID.

**Errors:**
- `ERR-NOT-MEMBER` — if the caller is not an active member.
- `ERR-INVALID-VALUE` — if `target-pct` exceeds 100 or `deadline-blocks` is zero.

---

#### `propose-offset-strategy`

```clarity
(define-public (propose-offset-strategy
    (title         (string-ascii 64))
    (description   (string-ascii 256))
    (offset-type   (string-ascii 32))
    (co2-target-kg uint)
    (cost-per-kg   uint)))
```

Creates a governance proposal for a carbon offset strategy. Common `offset-type` values include `"reforestation"` and `"direct-air-capture"`. If passed and executed, the strategy becomes available for member verification submissions.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `title` | `string-ascii 64` | Short human-readable title |
| `description` | `string-ascii 256` | Detailed description of the strategy |
| `offset-type` | `string-ascii 32` | Label identifying the offset methodology |
| `co2-target-kg` | `uint` | Total CO2 offset target in kilograms |
| `cost-per-kg` | `uint` | Estimated cost in uSTX per kilogram of CO2 offset |

**Returns:** `(ok uint)` — the newly created proposal ID.

**Errors:**
- `ERR-NOT-MEMBER` — if the caller is not an active member.
- `ERR-INVALID-VALUE` — if `co2-target-kg` is zero.

---

#### `propose-param-update`

```clarity
(define-public (propose-param-update
    (title       (string-ascii 64))
    (description (string-ascii 256))
    (param-name  (string-ascii 64))
    (new-value   uint)))
```

Creates a governance proposal to update a single governance parameter. If passed and executed, the parameter is updated immediately in contract state.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `title` | `string-ascii 64` | Short human-readable title |
| `description` | `string-ascii 256` | Rationale for the parameter change |
| `param-name` | `string-ascii 64` | Name of the parameter to update (see valid values below) |
| `new-value` | `uint` | The proposed new value |

**Valid `param-name` values:**

| Value | Governed Variable | Notes |
|---|---|---|
| `"voting-period"` | `voting-period` | Blocks per voting window |
| `"quorum-pct"` | `quorum-pct` | Must be 0–100 |
| `"approval-pct"` | `approval-pct` | Must be 0–100 |
| `"min-stake"` | `min-stake` | Minimum uSTX to join |

**Returns:** `(ok uint)` — the newly created proposal ID.

**Errors:**
- `ERR-NOT-MEMBER` — if the caller is not an active member.
- `ERR-INVALID-VALUE` — if `new-value` is zero.
- `ERR-INVALID-TYPE` — at execution time if `param-name` does not match a known parameter.

---

### Voting

---

#### `cast-vote`

```clarity
(define-public (cast-vote (proposal-id uint) (vote uint)))
```

Records a stake-weighted vote on an active proposal. Each member may vote exactly once per proposal. The caller's stake at the time of voting determines their vote weight.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to vote on |
| `vote` | `uint` | Vote choice: `u1` = YES, `u2` = NO, `u3` = ABSTAIN |

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-NOT-MEMBER` — if the caller is not an active member.
- `ERR-PROPOSAL-NOT-FOUND` — if the proposal ID does not exist.
- `ERR-PROPOSAL-NOT-ACTIVE` — if the proposal is not in `STATUS-ACTIVE`.
- `ERR-VOTING-CLOSED` — if the current block height exceeds `voting-ends-at`.
- `ERR-INVALID-VALUE` — if `vote` is not `u1`, `u2`, or `u3`.
- `ERR-ALREADY-VOTED` — if the caller has already voted on this proposal.

---

### Proposal Finalization and Execution

---

#### `finalize-proposal`

```clarity
(define-public (finalize-proposal (proposal-id uint)))
```

Evaluates the vote tally after the voting window has closed and updates the proposal status to either `STATUS-PASSED` or `STATUS-REJECTED`. This function is permissionless and can be called by any account, including non-members.

A proposal passes if both conditions are met:
1. The number of unique voters meets or exceeds `quorum-pct` of total members.
2. Weighted YES votes strictly exceed weighted NO votes (simple majority; abstentions do not count).

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to finalize |

**Returns:** `(ok uint)` — the new status code (`u2` for PASSED, `u3` for REJECTED).

**Errors:**
- `ERR-PROPOSAL-NOT-FOUND` — if the proposal ID does not exist.
- `ERR-PROPOSAL-NOT-ACTIVE` — if the proposal is not in `STATUS-ACTIVE`.
- `ERR-VOTING-OPEN` — if the voting window has not yet closed.

---

#### `execute-proposal`

```clarity
(define-public (execute-proposal (proposal-id uint)))
```

Enacts the on-chain action described by a passed proposal and marks it as `STATUS-EXECUTED`. The action taken depends on the proposal type:

- **BUDGET** — Creates a new `carbon-budgets` record and updates `active-budget-by-year`.
- **MILESTONE** — Creates a new `milestones` record with a deadline calculated from the current block.
- **OFFSET** — Creates a new `offset-strategies` record.
- **PARAM** — Updates the specified governance parameter variable.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the passed proposal to execute |

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-PROPOSAL-NOT-FOUND` — if the proposal ID does not exist.
- `ERR-PROPOSAL-NOT-ACTIVE` — if the proposal status is not `STATUS-PASSED`.
- `ERR-NOT-MEMBER` — if the caller is not an active member.
- `ERR-INVALID-TYPE` — if the proposal type is unrecognized.
- `ERR-INVALID-VALUE` — if a parameter value fails bounds checking at execution time.

---

### Milestone Achievement

---

#### `report-milestone-achieved`

```clarity
(define-public (report-milestone-achieved
    (milestone-id uint)
    (evidence-uri (string-ascii 128))))
```

Marks an active, unachieved milestone as complete. Any active member may submit this report. The block height at the time of the call is recorded as `achieved-at`.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `milestone-id` | `uint` | The ID of the milestone to mark as achieved |
| `evidence-uri` | `string-ascii 128` | URI pointing to supporting evidence (e.g., IPFS hash, public report URL) |

**Returns:** `(ok uint)` — the milestone ID on success.

**Errors:**
- `ERR-NOT-MEMBER` — if the caller is not an active member.
- `ERR-MILESTONE-NOT-FOUND` — if the milestone does not exist or is inactive.
- `ERR-ALREADY-FINALIZED` — if the milestone has already been marked as achieved.

---

### Offset Verification

---

#### `record-offset-verification`

```clarity
(define-public (record-offset-verification
    (offset-id    uint)
    (verified-kg  uint)
    (evidence-uri (string-ascii 128))))
```

Records a verified CO2 offset amount against an active offset strategy. Each member may submit one verification per strategy. The `verified-kg` amount is added to the strategy's cumulative `verified-kg` total.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `offset-id` | `uint` | The ID of the offset strategy being verified |
| `verified-kg` | `uint` | Amount of CO2 offset in kilograms confirmed by the verifier |
| `evidence-uri` | `string-ascii 128` | URI to verification documentation |

**Returns:** `(ok uint)` — the verified kilogram amount on success.

**Errors:**
- `ERR-NOT-MEMBER` — if the caller is not an active member.
- `ERR-OFFSET-NOT-FOUND` — if the offset strategy does not exist or is inactive.
- `ERR-INVALID-VALUE` — if `verified-kg` is zero.
- `ERR-ALREADY-VOTED` — if the caller has already submitted a verification for this strategy.

---

### Admin Functions

These functions are restricted to the `CONTRACT-OWNER` (the deployer's `tx-sender` address captured at deployment).

---

#### `cancel-proposal`

```clarity
(define-public (cancel-proposal (proposal-id uint)))
```

Cancels an active proposal before its voting window closes, setting its status to `STATUS-CANCELED`. Votes already cast are preserved in storage but the proposal cannot be finalized or executed.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the active proposal to cancel |

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-NOT-AUTHORIZED` — if the caller is not the contract owner.
- `ERR-PROPOSAL-NOT-FOUND` — if the proposal ID does not exist.
- `ERR-ALREADY-FINALIZED` — if the proposal is not in `STATUS-ACTIVE`.

---

#### `deactivate-budget`

```clarity
(define-public (deactivate-budget (budget-id uint)))
```

Sets the `is-active` flag of a carbon budget record to `false`. Does not affect the `active-budget-by-year` index.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `budget-id` | `uint` | The ID of the carbon budget to deactivate |

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-NOT-AUTHORIZED` — if the caller is not the contract owner.
- `ERR-BUDGET-NOT-FOUND` — if the budget ID does not exist.

---

#### `deactivate-milestone`

```clarity
(define-public (deactivate-milestone (milestone-id uint)))
```

Sets the `is-active` flag of a milestone record to `false`.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `milestone-id` | `uint` | The ID of the milestone to deactivate |

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-NOT-AUTHORIZED` — if the caller is not the contract owner.
- `ERR-MILESTONE-NOT-FOUND` — if the milestone ID does not exist.

---

#### `deactivate-offset`

```clarity
(define-public (deactivate-offset (offset-id uint)))
```

Sets the `is-active` flag of an offset strategy record to `false`. New verifications cannot be submitted against an inactive strategy.

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `offset-id` | `uint` | The ID of the offset strategy to deactivate |

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-NOT-AUTHORIZED` — if the caller is not the contract owner.
- `ERR-OFFSET-NOT-FOUND` — if the offset ID does not exist.

---

### Read-Only Queries

All read-only functions are free to call and do not require membership.

---

#### `get-proposal`

```clarity
(define-read-only (get-proposal (proposal-id uint)))
```

Returns the full proposal record as an optional tuple, or `none` if not found.

---

#### `get-member-info`

```clarity
(define-read-only (get-member-info (addr principal)))
```

Returns the member record for `addr` including `joined-at`, `stake`, `vote-count`, and `is-active`, or `none` if not found.

---

#### `get-carbon-budget`

```clarity
(define-read-only (get-carbon-budget (budget-id uint)))
```

Returns the full carbon budget record for the given ID, or `none` if not found.

---

#### `get-budget-for-year`

```clarity
(define-read-only (get-budget-for-year (year uint)))
```

Looks up the active budget ID for `year` and returns the corresponding carbon budget record, or `none` if no budget has been enacted for that year.

---

#### `get-milestone`

```clarity
(define-read-only (get-milestone (milestone-id uint)))
```

Returns the full milestone record for the given ID, or `none` if not found.

---

#### `get-offset-strategy`

```clarity
(define-read-only (get-offset-strategy (offset-id uint)))
```

Returns the full offset strategy record for the given ID, or `none` if not found.

---

#### `get-vote`

```clarity
(define-read-only (get-vote (proposal-id uint) (voter principal)))
```

Returns the vote record for a specific voter on a specific proposal, or `none` if no vote has been cast.

---

#### `get-offset-verification`

```clarity
(define-read-only (get-offset-verification (offset-id uint) (verifier principal)))
```

Returns the verification record submitted by `verifier` for the given offset strategy, or `none` if no verification has been submitted.

---

#### `get-governance-params`

```clarity
(define-read-only (get-governance-params))
```

Returns a tuple containing the current values of all governance parameters and counters:

```
{
  voting-period, quorum-pct, approval-pct, min-stake,
  member-count, treasury-balance,
  proposal-count, milestone-count, offset-count, budget-count
}
```

---

#### `is-dao-member`

```clarity
(define-read-only (is-dao-member (addr principal)))
```

Returns `true` if `addr` is an active DAO member, `false` otherwise.

---

#### `get-proposal-result`

```clarity
(define-read-only (get-proposal-result (proposal-id uint)))
```

Returns an evaluated summary of a proposal's vote outcome:

```
{
  status, yes-votes, no-votes, abstain-votes, total-voters,
  quorum-met: bool,
  passed: bool
}
```

Returns a zeroed default tuple if the proposal is not found.

---

#### `get-milestone-status`

```clarity
(define-read-only (get-milestone-status (milestone-id uint)))
```

Returns an enriched milestone summary that includes an `overdue` boolean flag, set to `true` when the current block height has exceeded `target-block` and the milestone has not yet been achieved.

```
{
  is-active, is-achieved, target-pct, target-block,
  achieved-at, evidence-uri, overdue: bool
}
```

---

#### `get-offset-progress`

```clarity
(define-read-only (get-offset-progress (offset-id uint)))
```

Returns a progress summary for an offset strategy:

```
{
  co2-target-kg, verified-kg, remaining-kg,
  pct-complete,   ;; 0-100 integer percentage
  is-active
}
```

---

## Proposal Lifecycle

```
[Member] propose-*
        |
        v
   STATUS-ACTIVE  <--- cast-vote (during voting window)
        |
        | (voting window closes)
        v
 finalize-proposal
        |
   +---------+
   |         |
PASSED   REJECTED
   |
execute-proposal
   |
EXECUTED
```

A proposal in `STATUS-ACTIVE` may also be moved to `STATUS-CANCELED` by the contract owner via `cancel-proposal` at any time before the voting window closes.

---

## Proposal Types

| Constant | Value | Proposal Function | Execution Effect |
|---|---|---|---|
| `PROPOSAL-TYPE-BUDGET` | `u1` | `propose-carbon-budget` | Creates a `carbon-budgets` record |
| `PROPOSAL-TYPE-MILESTONE` | `u2` | `propose-milestone` | Creates a `milestones` record |
| `PROPOSAL-TYPE-OFFSET` | `u3` | `propose-offset-strategy` | Creates an `offset-strategies` record |
| `PROPOSAL-TYPE-PARAM` | `u4` | `propose-param-update` | Updates a governance parameter variable |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for Clarinet JS SDK tests)
- [Git](https://git-scm.com/)

### Install Clarinet

**macOS (Homebrew):**

```bash
brew install clarinet
```

**Linux / Windows (via pre-built binary):**

Download the latest release from the [Clarinet releases page](https://github.com/hirosystems/clarinet/releases) and place the binary on your `PATH`.

**Verify installation:**

```bash
clarinet --version
```

### Clone the Repository

```bash
git clone https://github.com/your-org/netzero-gov.git
cd netzero-gov
```

### Project Structure

```
netzero-gov/
├── Clarinet.toml
├── contracts/
│   └── NetZeroGov.clar
├── tests/
│   └── NetZeroGov.test.ts
└── settings/
    ├── Devnet.toml
    ├── Testnet.toml
    └── Mainnet.toml
```

### Initialize the Clarinet Project (new project only)

If you are setting up from scratch rather than cloning:

```bash
clarinet new netzero-gov
cd netzero-gov
clarinet contract new NetZeroGov
```

Copy the contract source into `contracts/NetZeroGov.clar`.

---

## Running Tests

Start the Clarinet console to interact with the contract manually:

```bash
clarinet console
```

Run the automated test suite:

```bash
clarinet test
```

Run tests with verbose output:

```bash
clarinet test --reporter verbose
```

Check the contract for syntax and type errors without running tests:

```bash
clarinet check
```

---

## Deployment

### Step 1 — Configure Network Settings

Edit the appropriate settings file for your target network.

**`settings/Devnet.toml`** (local development):

```toml
[network]
name = "devnet"

[accounts.deployer]
mnemonic = "your twelve word mnemonic phrase here for local development only"
balance = 100_000_000_000
```

**`settings/Testnet.toml`**:

```toml
[network]
name = "testnet"

[accounts.deployer]
mnemonic = "your twelve word mnemonic phrase here"
```

### Step 2 — Verify Contract Configuration

Ensure `Clarinet.toml` references the contract correctly:

```toml
[contracts.NetZeroGov]
path = "contracts/NetZeroGov.clar"
clarity_version = 3
epoch = "3.0"
```

### Step 3 — Deploy to Local Devnet

Start a local Stacks devnet node (requires Docker):

```bash
clarinet devnet start
```

The contract is automatically deployed to the devnet at startup based on `Clarinet.toml`.

### Step 4 — Deploy to Testnet

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

You will be prompted to confirm the deployment transaction. Ensure your deployer account has sufficient STX to cover transaction fees.

### Step 5 — Deploy to Mainnet

```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

Review the generated deployment plan carefully before confirming. The `CONTRACT-OWNER` constant is permanently set to `tx-sender` at deployment time and cannot be changed after the contract is live.

### Step 6 — Verify Deployment

After deployment, retrieve the contract's governance parameters to confirm it is live:

```bash
# Using the Stacks CLI
stx call_read_only_fn \
  <deployer-address>.NetZeroGov \
  get-governance-params \
  '[]' \
  <deployer-address> \
  --testnet
```

---

## Usage Examples

The following examples use the Clarinet console (`clarinet console`). Replace `'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM` with the appropriate principal for your environment.

### Join the DAO

```clarity
(contract-call? .NetZeroGov join-dao)
```

### Propose a Carbon Budget

```clarity
(contract-call? .NetZeroGov propose-carbon-budget
  "2030 Carbon Budget"
  "Annual CO2 emission limit for the 2030 target year aligned with Paris Agreement pathways."
  u2030
  u50000000)
```

### Propose a Green-Energy Milestone

```clarity
(contract-call? .NetZeroGov propose-milestone
  "50% Renewable by 2028"
  "Achieve 50% renewable energy share across community-tracked installations."
  u50
  u105120)
```

### Propose an Offset Strategy

```clarity
(contract-call? .NetZeroGov propose-offset-strategy
  "Coastal Reforestation Program"
  "Plant native mangrove species across 500 hectares of coastal land."
  "reforestation"
  u10000000
  u500)
```

### Cast a Vote

```clarity
;; u1 = YES, u2 = NO, u3 = ABSTAIN
(contract-call? .NetZeroGov cast-vote u1 u1)
```

### Finalize a Proposal

```clarity
(contract-call? .NetZeroGov finalize-proposal u1)
```

### Execute a Passed Proposal

```clarity
(contract-call? .NetZeroGov execute-proposal u1)
```

### Report a Milestone as Achieved

```clarity
(contract-call? .NetZeroGov report-milestone-achieved
  u1
  "ipfs://bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi")
```

### Record an Offset Verification

```clarity
(contract-call? .NetZeroGov record-offset-verification
  u1
  u250000
  "ipfs://bafkreihdwdcefgh4dqkjv67uzcmw7ojee6xedzdetojuzjevtenxquvyku")
```

### Query Governance State

```clarity
(contract-call? .NetZeroGov get-governance-params)
(contract-call? .NetZeroGov get-proposal u1)
(contract-call? .NetZeroGov get-proposal-result u1)
(contract-call? .NetZeroGov get-budget-for-year u2030)
(contract-call? .NetZeroGov get-milestone-status u1)
(contract-call? .NetZeroGov get-offset-progress u1)
```

---

## License

This project is released under the MIT License. See `LICENSE` for details.