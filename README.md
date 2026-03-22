# Campaign

Advertising Creative IP Protection on Stacks

Campaign is a Clarity smart contract that anchors advertising creative work — campaign concepts, taglines, and strategic frameworks — on the Stacks blockchain before a pitch deck ever leaves the room. By hashing and timestamping creative briefs at registration, Campaign provides verifiable proof of authorship, supports structured licensing, and includes an on-chain dispute resolution system backed by approved arbiters.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Constants and Error Codes](#constants-and-error-codes)
- [Contract Functions](#contract-functions)
  - [Public Functions](#public-functions)
  - [Read-Only Functions](#read-only-functions)
- [Data Structures](#data-structures)
- [Fee Schedule](#fee-schedule)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)

---

## Features

- **Proof of authorship** — SHA-256 fingerprint of a creative brief is stored on-chain at registration, anchoring a tamper-proof timestamp to the Stacks block height.
- **Creative type classification** — Concepts, taglines, strategic frameworks, visual identity directions, and mixed works are each represented by a distinct type code.
- **Royalty configuration** — Owners set a royalty rate in basis points (0–10000) at registration time.
- **Transfer locking** — Campaigns can be locked for a configurable number of blocks to prevent ownership transfers during a negotiation window.
- **Structured licensing** — Owners grant time-limited or perpetual licenses to named principals with defined usage scopes, exclusivity flags, and fee collection.
- **License revocation** — Owners can deactivate any license at any time.
- **Dispute resolution** — Any non-owner principal may file a dispute by paying a fee. Approved arbiters adjudicate outcomes, with the option to transfer ownership to the prevailing claimant.
- **Arbiter registry** — The contract owner manages a whitelist of active arbiters and tracks their resolved case counts.
- **Archiving** — Owners may permanently archive campaigns, preventing further licensing, disputes, or transfers.
- **Transfer history** — Every ownership transfer is logged with sender, recipient, and block height.
- **Treasury management** — Registration and dispute fees accumulate in a tracked treasury, withdrawable by the contract owner.
- **Content hash verification** — Any party can verify a proposed hash against the on-chain fingerprint without revealing the underlying creative brief.

---

## Architecture Overview

```
                         ┌────────────────────┐
                         │   CONTRACT OWNER   │
                         │  add/deactivate    │
                         │  arbiters; withdraw│
                         │  treasury          │
                         └────────┬───────────┘
                                  │
              ┌───────────────────┼───────────────────┐
              │                   │                   │
       ┌──────▼──────┐   ┌────────▼───────┐  ┌───────▼──────┐
       │  CAMPAIGN   │   │    LICENSES    │  │   DISPUTES   │
       │  OWNER      │   │  (per campaign │  │  (filed by   │
       │  register   │   │   per licensee)│  │   any non-   │
       │  transfer   │   │                │  │   owner)     │
       │  archive    │   └────────────────┘  └──────────────┘
       │  update     │                              │
       │  metadata   │                       ┌──────▼──────┐
       │  grant /    │                       │   ARBITER   │
       │  revoke     │                       │  resolve    │
       │  licenses   │                       │  dispute    │
       └─────────────┘                       └─────────────┘
```

---

## Constants and Error Codes

### Status Codes

| Constant | Value | Meaning |
|---|---|---|
| `STATUS-DRAFT` | `u0` | Reserved; not currently assigned |
| `STATUS-REGISTERED` | `u1` | Active and unencumbered |
| `STATUS-LICENSED` | `u2` | At least one license has been granted |
| `STATUS-DISPUTED` | `u3` | An open dispute is in progress |
| `STATUS-ARCHIVED` | `u4` | Permanently archived; no further actions |

### Dispute Status Codes

| Constant | Value | Meaning |
|---|---|---|
| `DISPUTE-OPEN` | `u0` | Filed and awaiting arbiter resolution |
| `DISPUTE-RESOLVED` | `u1` | Claimant prevailed |
| `DISPUTE-DISMISSED` | `u2` | Respondent prevailed |

### Creative Type Codes

| Constant | Value | Meaning |
|---|---|---|
| `TYPE-CONCEPT` | `u0` | Full campaign concept |
| `TYPE-TAGLINE` | `u1` | Tagline or slogan |
| `TYPE-FRAMEWORK` | `u2` | Strategic framework |
| `TYPE-VISUAL` | `u3` | Visual identity direction |
| `TYPE-MIXED` | `u4` | Combination of multiple types |

### Error Codes

| Constant | Code | Description |
|---|---|---|
| `ERR-NOT-OWNER` | `u100` | Caller is not the contract owner |
| `ERR-NOT-FOUND` | `u101` | Resource does not exist |
| `ERR-ALREADY-EXISTS` | `u102` | Resource already exists |
| `ERR-UNAUTHORIZED` | `u103` | Caller is not authorized for this action |
| `ERR-INVALID-PARAMS` | `u104` | One or more parameters are invalid |
| `ERR-ALREADY-LICENSED` | `u105` | Licensee already holds an active license |
| `ERR-NOT-LICENSED` | `u106` | No active license found |
| `ERR-LICENSE-EXPIRED` | `u107` | License has passed its expiry block |
| `ERR-CAMPAIGN-LOCKED` | `u108` | Campaign is within its transfer lock window |
| `ERR-CAMPAIGN-DISPUTED` | `u109` | Campaign has an open dispute |
| `ERR-DISPUTE-NOT-FOUND` | `u110` | Dispute ID does not exist |
| `ERR-DISPUTE-RESOLVED` | `u111` | Dispute has already been resolved |
| `ERR-INSUFFICIENT-FEE` | `u112` | Fee amount is below the required minimum |
| `ERR-TRANSFER-FAILED` | `u113` | STX transfer failed |

---

## Contract Functions

### Public Functions

---

#### `register-campaign`

Registers a new campaign concept on-chain. The caller pays a registration fee of 5 STX, which is deposited into the contract treasury. A unique campaign ID is returned on success.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `title` | `(string-ascii 128)` | Human-readable campaign title. Must be non-empty. |
| `creative-type` | `uint` | One of the five type constants (0–4). |
| `content-hash` | `(buff 32)` | SHA-256 hash of the full creative brief or pitch deck. |
| `description` | `(string-ascii 256)` | Public-facing summary. Must not include confidential material. |
| `brand` | `(string-ascii 64)` | Optional brand or client name. |
| `royalty-rate-bps` | `uint` | Royalty rate in basis points (0–10000). |
| `lock-duration` | `uint` | Number of blocks to freeze ownership transfers. Use `u0` for no lock. |

**Returns** `(ok uint)` — the new campaign ID, or an error response.

---

#### `transfer-campaign`

Transfers ownership of a campaign to another principal. Blocked while the campaign is within its lock window or under an active dispute.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `campaign-id` | `uint` | ID of the campaign to transfer. |
| `new-owner` | `principal` | Recipient principal. Must differ from the caller. |

**Returns** `(ok true)` or an error response.

---

#### `grant-license`

Grants a usage license for a campaign to a specified licensee. The licensee pays the fee directly to the campaign owner at the time of the call. Only one license per licensee per campaign is permitted; use `revoke-license` before re-granting.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `campaign-id` | `uint` | ID of the campaign to license. |
| `licensee` | `principal` | Principal receiving the license. |
| `fee-amount` | `uint` | License fee in micro-STX. Must be >= 1,000,000 (1 STX). |
| `expires-at` | `uint` | Block height at which the license expires. Use `u0` for a perpetual license. |
| `usage-scope` | `(string-ascii 128)` | Plain-language description of permitted use. |
| `is-exclusive` | `bool` | Whether the license is exclusive to this licensee. |

**Returns** `(ok true)` or an error response.

---

#### `revoke-license`

Deactivates an existing license. Only the campaign owner may revoke. The license record is retained on-chain with `is-active` set to `false`.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `campaign-id` | `uint` | ID of the campaign. |
| `licensee` | `principal` | Principal whose license is being revoked. |

**Returns** `(ok true)` or an error response.

---

#### `file-dispute`

Files a dispute against a campaign owner. The caller (claimant) must not be the campaign owner and must pay a dispute fee of 2 STX deposited into the contract treasury. The campaign status is immediately set to `STATUS-DISPUTED`, freezing licensing, transfers, and further disputes until the arbiter resolves it.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `campaign-id` | `uint` | ID of the campaign being disputed. |
| `reason` | `(string-ascii 256)` | Description of the claim. Must be non-empty. |
| `evidence-hash` | `(buff 32)` | SHA-256 hash of supporting evidence. |

**Returns** `(ok uint)` — the new dispute ID, or an error response.

---

#### `resolve-dispute`

Resolves an open dispute. Only principals registered as active arbiters may call this function. If `outcome` is `true`, the claimant prevails and ownership is transferred to them. If `false`, the original owner retains ownership. In both cases, the campaign status returns to `STATUS-REGISTERED`.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `dispute-id` | `uint` | ID of the dispute to resolve. |
| `outcome` | `bool` | `true` = claimant prevails; `false` = respondent prevails. |
| `resolution` | `(string-ascii 256)` | Written explanation of the arbiter's decision. Must be non-empty. |

**Returns** `(ok true)` or an error response.

---

#### `archive-campaign`

Permanently archives a campaign. This action is irreversible. Archived campaigns cannot be licensed, disputed, transferred, or archived again. Only the campaign owner may archive; the campaign must not be under active dispute.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `campaign-id` | `uint` | ID of the campaign to archive. |

**Returns** `(ok true)` or an error response.

---

#### `update-metadata`

Updates the public `description` and `brand` fields of a campaign. The `title` and `content-hash` are immutable after registration. The campaign must not be archived.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `campaign-id` | `uint` | ID of the campaign to update. |
| `description` | `(string-ascii 256)` | New public description. |
| `brand` | `(string-ascii 64)` | New brand or client name. |

**Returns** `(ok true)` or an error response.

---

#### `add-arbiter`

Registers a new arbiter principal in the arbiter whitelist. Contract owner only.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `arbiter` | `principal` | Principal to register as an active arbiter. |

**Returns** `(ok true)` or an error response.

---

#### `deactivate-arbiter`

Marks an existing arbiter as inactive. The arbiter record is preserved for historical case counts. Contract owner only.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `arbiter` | `principal` | Principal to deactivate. |

**Returns** `(ok true)` or an error response.

---

#### `withdraw-treasury`

Transfers an amount from the contract treasury to a specified recipient. Contract owner only. The amount must not exceed the tracked treasury balance.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Amount in micro-STX to withdraw. |
| `recipient` | `principal` | Principal receiving the funds. |

**Returns** `(ok true)` or an error response.

---

### Read-Only Functions

---

#### `get-campaign`

Returns the full campaign record for a given ID, or `none` if not found.

**Parameters:** `(campaign-id uint)`

---

#### `get-campaign-owner`

Returns `(some principal)` for the current owner of a campaign, or `none` if not found.

**Parameters:** `(campaign-id uint)`

---

#### `get-campaign-status`

Returns `(some uint)` for the current status code of a campaign, or `none` if not found.

**Parameters:** `(campaign-id uint)`

---

#### `get-license`

Returns the full license record for a specific campaign-licensee pair, or `none`.

**Parameters:** `(campaign-id uint)` `(licensee principal)`

---

#### `is-license-valid`

Returns `true` only if the license exists, is active, and has not yet expired (i.e., either `expires-at` is `u0` or the current block height is less than `expires-at`).

**Parameters:** `(campaign-id uint)` `(licensee principal)`

---

#### `get-dispute`

Returns the full dispute record for a given dispute ID, or `none`.

**Parameters:** `(dispute-id uint)`

---

#### `get-owner-campaigns`

Returns the list of campaign IDs registered by an owner. Up to 64 IDs are tracked per owner.

**Parameters:** `(owner principal)`

---

#### `get-transfer-history`

Returns a single transfer log entry identified by campaign ID and transfer index, or `none`.

**Parameters:** `(campaign-id uint)` `(transfer-index uint)`

---

#### `get-transfer-count`

Returns the total number of recorded transfers for a campaign.

**Parameters:** `(campaign-id uint)`

---

#### `get-arbiter-info`

Returns the arbiter record (active status and resolved case count) for a given principal, or `none`.

**Parameters:** `(arbiter principal)`

---

#### `get-treasury-balance`

Returns the current tracked treasury balance in micro-STX.

**Parameters:** none

---

#### `get-next-ids`

Returns a map containing the next available campaign ID and dispute ID. Useful for off-chain indexers.

**Parameters:** none

---

#### `verify-content-hash`

Returns `true` if the provided 32-byte hash matches the `content-hash` stored on-chain for the given campaign. Use this to prove authorship of a creative brief without disclosing its contents.

**Parameters:** `(campaign-id uint)` `(proposed-hash (buff 32))`

---

#### `is-transferable`

Returns `true` if the campaign's transfer lock has expired or was never set.

**Parameters:** `(campaign-id uint)`

---

## Data Structures

### `campaigns` map

Key: `{ campaign-id: uint }`

| Field | Type | Description |
|---|---|---|
| `owner` | `principal` | Current owner of the campaign |
| `title` | `(string-ascii 128)` | Immutable campaign title |
| `creative-type` | `uint` | Type code (0–4) |
| `content-hash` | `(buff 32)` | Immutable SHA-256 fingerprint |
| `description` | `(string-ascii 256)` | Mutable public description |
| `brand` | `(string-ascii 64)` | Mutable brand name |
| `status` | `uint` | Current status code (0–4) |
| `registered-at` | `uint` | Stacks block height at registration |
| `locked-until` | `uint` | Block height until transfers are frozen; `u0` = no lock |
| `license-count` | `uint` | Running count of licenses granted |
| `dispute-count` | `uint` | Running count of disputes filed |
| `royalty-rate-bps` | `uint` | Royalty rate in basis points (0–10000) |

### `licenses` map

Key: `{ campaign-id: uint, licensee: principal }`

| Field | Type | Description |
|---|---|---|
| `granted-by` | `principal` | Owner who granted the license |
| `granted-at` | `uint` | Block height of grant |
| `expires-at` | `uint` | Expiry block height; `u0` = perpetual |
| `fee-paid` | `uint` | Fee paid in micro-STX |
| `usage-scope` | `(string-ascii 128)` | Permitted usage description |
| `is-exclusive` | `bool` | Exclusivity flag |
| `is-active` | `bool` | Active flag; set to `false` on revocation |

### `disputes` map

Key: `{ dispute-id: uint }`

| Field | Type | Description |
|---|---|---|
| `campaign-id` | `uint` | Disputed campaign |
| `claimant` | `principal` | Principal who filed the dispute |
| `respondent` | `principal` | Campaign owner at time of filing |
| `reason` | `(string-ascii 256)` | Stated basis for the claim |
| `evidence-hash` | `(buff 32)` | SHA-256 hash of supporting evidence |
| `filed-at` | `uint` | Block height of filing |
| `resolved-at` | `uint` | Block height of resolution; `u0` if open |
| `status` | `uint` | Dispute status code (0–2) |
| `resolution` | `(string-ascii 256)` | Arbiter's written decision |
| `arbiter` | `(optional principal)` | Resolving arbiter; `none` if open |

---

## Fee Schedule

| Action | Fee | Recipient |
|---|---|---|
| Register campaign | 5 STX (5,000,000 micro-STX) | Contract treasury |
| File dispute | 2 STX (2,000,000 micro-STX) | Contract treasury |
| Grant license | >= 1 STX (1,000,000 micro-STX, caller sets amount) | Campaign owner directly |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- Node.js >= 18 (for Clarinet's test runner)
- Git

### Clone the repository

```bash
git clone https://github.com/your-org/campaign.git
cd campaign
```

### Install Clarinet

On macOS via Homebrew:

```bash
brew install clarinet
```

On Linux or Windows (via the Clarinet installer):

```bash
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
cargo install clarinet
```

Verify the installation:

```bash
clarinet --version
```

### Initialize the project (if starting from scratch)

```bash
clarinet new campaign
cd campaign
```

Place the contract source at `contracts/campaign.clar`. Then register it in `Clarinet.toml`:

```toml
[contracts.campaign]
path = "contracts/campaign.clar"
clarity_version = 2
epoch = "2.5"
```

### Check the contract

```bash
clarinet check
```

A clean run produces no warnings or errors. Address any issues before proceeding.

---

## Running Tests

Write tests in the `tests/` directory using Clarinet's Vitest integration or the Clarity REPL.

### Start the REPL

```bash
clarinet console
```

Example REPL session:

```clarity
;; Register a campaign
(contract-call? .campaign register-campaign
  "Summer Refresh 2025"
  u0
  0x<32-byte-hex-hash>
  "A bold hydration campaign targeting Gen Z consumers."
  "BrandCo"
  u500
  u1000
)

;; Check campaign details
(contract-call? .campaign get-campaign u1)

;; Verify content hash
(contract-call? .campaign verify-content-hash u1 0x<32-byte-hex-hash>)
```

### Run the automated test suite

```bash
clarinet test
```

Tests live in `tests/campaign.test.ts`. To run a specific test file:

```bash
clarinet test tests/campaign.test.ts
```

---

## Deployment

### Testnet deployment

1. Configure your deployer wallet in `settings/Testnet.toml`:

```toml
[accounts.deployer]
mnemonic = "your twenty four word mnemonic phrase here"
```

2. Fund the deployer address with testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

3. Deploy using Clarinet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

4. Confirm deployment by searching for the deployer address on the [Stacks Testnet Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet deployment

1. Configure your deployer wallet in `settings/Mainnet.toml`:

```toml
[accounts.deployer]
mnemonic = "your twenty four word mnemonic phrase here"
```

2. Ensure the deployer address holds sufficient STX to cover:
   - Transaction fees for contract deployment (variable, typically < 1 STX)
   - Any initial setup calls (arbiter registration, etc.)

3. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

4. Inspect the generated plan in `deployments/`. Confirm all contract names, addresses, and call sequences are correct.

5. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

6. After deployment, register at least one arbiter by calling `add-arbiter` from the deployer address:

```bash
stx call add-arbiter \
  --contract-address <deployer-address>.campaign \
  --arg principal:<arbiter-principal> \
  --fee 1000 \
  --nonce <nonce> \
  --network mainnet
```

---

## Security Considerations

- **Content hash integrity** — The `content-hash` field is immutable after registration. Always SHA-256 hash the exact bytes of the final creative brief before calling `register-campaign`. Any modification to the document after registration will produce a different hash and fail `verify-content-hash`.
- **Royalty rate** — `royalty-rate-bps` is stored but not currently enforced in sublicensing calculations by the contract. Enforcement logic should be added in an upgraded version or handled by an off-chain process that reads this field.
- **Arbiter trust** — The contract owner has unilateral authority to add and deactivate arbiters. Use a multisig principal as the `CONTRACT-OWNER` in production environments to prevent single-key compromise.
- **Treasury withdrawal** — `withdraw-treasury` can be called at any time by the contract owner. Ensure the deployer key is stored securely.
- **Owner campaign list capacity** — Each owner address can track a maximum of 64 campaign IDs in `owner-campaigns`. Additional campaigns can still be registered and owned beyond this limit, but they will not appear in the `get-owner-campaigns` read-only result. Off-chain indexing is recommended for high-volume users.
- **Transfer lock** — The `locked-until` block height is set at registration and cannot be modified afterward. Choose the lock duration carefully; it cannot be shortened once set.
- **Dispute fee is non-refundable** — The 2 STX dispute fee is deposited into the treasury regardless of the dispute outcome. This is by design to deter frivolous filings.
- **Re-entrancy** — All STX transfers use `stx-transfer?` and state updates follow the checks-effects-interactions pattern, mitigating re-entrancy risk within Clarity's execution model.