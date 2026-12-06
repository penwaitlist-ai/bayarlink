# BayarLink — stablecoin payment links on QDay Aevum

> **Create a link. Share it. Get paid.** BayarLink turns any stablecoin amount into a
> shareable payment link (URL + QR code) that settles in **tUSD8** on the
> **QDay Aevum Testnet** — directly from payer to payee, in one transaction,
> with no custodian in between.

Built for the **Aevum Builder Challenge #1** on DoraHacks (track: **Invoice Payments**).

---

## The problem

Asking someone to pay you in stablecoins still means pasting a raw wallet
address into a chat, agreeing on an amount out-of-band, and then manually
checking whether "the money arrived". There is no invoice, no receipt, and no
way for the payer to be sure they are paying the right person the right amount.

## The solution

BayarLink gives every payment request an on-chain identity:

1. **Create** — the payee enters an amount and a note ("Logo design — final
   payment"). The `BayarLink` contract records it and issues a link id.
2. **Share** — the payee sends the link (`#/pay/<id>`) or its QR code anywhere:
   chat, email, an invoice PDF.
3. **Pay** — the payer opens the link, sees the exact amount, note and payee
   address *from the contract* (not from editable page text), approves tUSD8
   and pays. The token moves **straight from the payer to the payee** in the
   same transaction.
4. **Receipt** — the `LinkPaid` event is the receipt: amount, payer, payee and
   timestamp, verifiable by anyone on the Aevum Explorer. The payee's dashboard
   reads link status from contract events, so "did they pay yet?" answers
   itself.

## Why it's safe

- **Non-custodial by construction.** `BayarLink` never holds funds — it calls
  `transferFrom(payer, payee, amount)` and nothing else. Its own token balance
  is always zero (asserted in the tests).
- **No owner, no admin, no withdraw.** There is nothing to rug and nothing to
  upgrade. The token address is `immutable`.
- **Exact amounts.** A link can only be settled in full, exactly once. Partial
  or repeat payments revert.
- **Checks-effects-interactions** ordering in `pay()`, and the payment is
  recorded before the external call.

## Architecture

```
contracts/BayarLink.sol     The whole protocol: create / pay / cancel / read links
test/BayarLink.t.sol        10 unit tests (mock tUSD8)
test/fork/AevumFork.t.sol   Fork test against the REAL tUSD8 on Aevum testnet
web/                        Static dApp (no build step): create links, QR codes,
                            pay page, and an event-driven dashboard
scripts/e2e-local.sh        Full rehearsal on a local Shanghai anvil chain
scripts/deploy-aevum.sh     One-command deployment to Aevum testnet
```

The frontend talks to Aevum two ways: reads go through the public RPC
(`https://rpc-test.qday.info`) with a plain JSON-RPC provider — event scans are
chunked to respect Aevum's 1,000-block `eth_getLogs` limit — and writes go
through the visitor's own wallet (MetaMask or any EIP-3085 wallet; the app
adds chain 44005 for you).

## Network — QDay Aevum Testnet

| Item | Value |
| --- | --- |
| Chain ID | `44005` |
| RPC | `https://rpc-test.qday.info` |
| Explorer | https://explorer-test.qday.info |
| Gas token | tQDAY (testnet) |
| Stablecoin | tUSD8 — `0x456569838f1d43009A91ebA4263147Afd7233483` (6 decimals) |
| EVM version | Shanghai (the project compiles with `evm_version = "shanghai"`) |

## Deployment

| Item | Value |
| --- | --- |
| BayarLink contract | **Deployment pending** — see the status note below |
| Deployer / demo merchant | `0xF60cBCfFE6cf82DFb5D6246D1F2a3d02f4C9E570` |
| Demo payer | `0xe70E2501A01587eCd648471FdaDF035b8E4BF405` |

> **Status note (6 Dec 2026).** The contract is written, unit-tested
> (10/10) and proven end-to-end against the real tUSD8 on an Aevum fork, and
> the deploy script is a single command (`scripts/deploy-aevum.sh`). The one
> remaining step is funding the deployer with testnet tQDAY: at the time of
> writing the official web faucet's contract balance is empty (its `claim()`
> is operator-only, gated by a captcha and a mainnet-balance eligibility
> check, and the tUSD8 drip requires a Trellis account sign-in). As soon as
> the deployer receives tQDAY + tUSD8 from the faucet, deployment and the
> first live payment take under a minute. This README will be updated with
> the contract address and transaction hashes at that point.
>
> Note: Aevum's explorer does not support contract verification yet
> (per the official starter-kit docs), so — as the organizers advise — the
> deployed bytecode corresponds exactly to `contracts/BayarLink.sol` at the
> commit linked in the submission.

## Run it locally

Requirements: [Foundry](https://book.getfoundry.sh/) (forge/cast/anvil). No
other dependencies — the test suite is self-contained and builds offline.

```bash
# Unit tests
forge test

# Fork test against the real tUSD8 on Aevum testnet (read-only; prank-based)
forge test --fork-url https://rpc-test.qday.info --match-contract AevumForkTest

# Full end-to-end rehearsal on a local Shanghai chain
bash scripts/e2e-local.sh

# Frontend (point it at a local deployment if you like)
cd web && python3 -m http.server 8000
# http://localhost:8000/?contract=<address>&rpc=http://127.0.0.1:8545&chain=31337
```

## Tech

Solidity 0.8.20 (Shanghai), Foundry, vanilla JavaScript + ethers v6, QR codes
via `qrcode-generator`. No backend, no database — the chain is the database.

## Credits & license

Chain parameters and faucet/explorer behaviour were taken from the official
QDay Aevum starter-kit documentation. All BayarLink code in this repository
was written from scratch during the challenge build window (16 Nov – 11 Dec
2026). MIT licensed — see [LICENSE](LICENSE).
