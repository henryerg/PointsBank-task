# Assignment: Full Stack Engineer (Elixir Back End Focus)

## Overview

This assignment evaluates how you design and build a money-adjacent backend service, and how you work with AI coding tools while doing it.

**We expect you to build this with AI.** Claude Code, Cursor, whatever you normally use. That is how we work day to day, and we are not interested in whether you can type Elixir from memory. What we are interested in is the part AI does not do for you: how you frame the problem and where you draw boundaries.

This brief is **deliberately underspecified in places**. Some of the questions you will hit have no answer in this document. Resolve them as you see fit and record what you decided.

**Submission:** a GitHub repository, plus a 60-minute call to walk us through it.

---

## The brief: a loyalty programme's points bank

You are building the core of a loyalty programme — the kind an airline or a large hospitality group runs. You issue the points, you hold the members' balances, and partner businesses pay you to award points to those members.

### The parties

- **You.** The programme. You issue the currency and you are the system of record for every balance in it.
- **Buyer** — a partner business that buys points from you and awards them to members. A retailer, a hotel group, a credit card issuer.
- **Member** — an end-user enrolled in your programme, identified by a membership number. Their points balance is held by you.

### What you hold

- **A prepaid balance per buyer**, in EUR. Buyers top it up in advance and it is drawn down as they award points.
- **A points balance per member.** This is the real thing — the number the member sees and the number you are accountable for.

A buyer awarding points therefore moves your obligation rather than creating one: before it, you owe the buyer the value they prepaid; after it, you owe a member the points. Your total obligation does not change. Your ledger has to show that, and it has to close — every entry balances, and nothing escapes.

### What a point costs

There is no fixed exchange rate in this system.

**Every buyer is priced individually**, and **each buyer's price changes over time** — renegotiated, discounted for a campaign, revised periodically. Two buyers awarding the same number of points on the same day may draw very different amounts from their prepaid balances, and the same buyer awarding the same number of points six months apart may draw a different amount again.

The price that applies to an award is the one in force for that buyer at the moment of the award, and it is still the price that applies when you produce the statement for that period a year later.

### What is not in scope

**Members cannot spend, redeem or transfer points.** There is no burn flow in this assignment. A member's balance goes up when a buyer awards, and down only when that award is reversed. Do not build redemption.

**There is no postpaid or credit arrangement.** Every buyer is prepaid. A buyer with insufficient prepaid balance cannot award.

### What makes it non-trivial

1. Pricing is **per buyer and moves over time**, as above.
2. Awards can be **reversed, in full or in part**.
3. A statement for a past period must **reproduce exactly**, to the cent, no matter what has changed since.
4. Anything you depend on outside your own database is **somebody else's system**, and it is not always up.

---

## Core requirements

### 1. Domain and architecture

Design this around the **domain**, not around the framework.

We build in **Domain-Driven Design** terms: bounded contexts with a ubiquitous language, expressed in Phoenix as **contexts**; external dependencies sit behind **ports and adapters** (Elixir behaviours); and the domain logic is a **functional core** with a thin imperative shell at the edges. The web layer is a delivery mechanism and nothing more.

What we do **not** want is an MVC-shaped application — controllers, models and a `services/` folder, organised by technical role, with business rules spread across the HTTP layer. That structure tells us nothing about how you think about a domain.

Concretely:

- Separate the domain into distinct contexts with real boundaries.
- Contexts talk to each other through well-defined interfaces, not by reaching into each other's schemas.
- Business rules live in the domain, not in controllers and not in Ecto changesets acting as a stand-in for a domain model.
- Web and business logic are clearly separated. This matters to us a lot.

### 2. The API

A buyer-facing REST API covering at minimum:

- **Top up** a buyer's prepaid balance.
- **Award** points to a member, by membership number.
- **Reverse** an award, in full or in part.
- **Read** a buyer's prepaid balance.
- **Read** a member's points balance.
- **Read** a buyer's statement for a given period.

With proper status codes, input validation, and error responses a buyer integrating against this could actually act on.

A member may receive awards from many different buyers. One membership number, one balance, many sources.

### 3. The ledger

A **double-entry ledger** is the source of truth for every balance and every statement figure. Both the points side and the money side.

It is a closed system: buyer prepaid balances and member points balances are both your liabilities, and an award moves value between them. At any moment, what you have been paid for and what you owe must agree. Balances are derived from the ledger, not asserted alongside it.

Every top-up, award and reversal has to be reconstructable, with the rate that applied at the time.

### 4. Background processing

Use **Oban** for at least:

- A nightly **reconciliation** job that checks derived balances against the ledger and reports any drift.
- Asynchronous **notification** of the buyer when a statement is ready.

Configure retry policies deliberately and be ready to explain them.

### 5. External dependencies

External services sit behind a **behaviour**, with a real implementation and a test double. At minimum:

- A **notification service**, which emails the buyer when a statement is ready.

**How buyers top up is your call.** It can be an internal operation, or a card payment taken through a payment provider (mocked, of course). If you take payments, that provider is a second external dependency and the same rules apply to it.

Tests must not depend on any external service being reachable.

### 6. Frontend

A small **React and TypeScript** application covering two features:

- **Statements.** View a buyer's statement for a selected period: its entries and its totals.
- **Awards.** Award points to a member, and reverse an award in full or in part, with the validation and error states a real operator would need.

**The same architectural expectations apply here as on the backend.** We want to see domain-driven structure in the frontend, not a `components/`, `hooks/`, `services/` layout organised by technical role:

- Structure by feature and domain, not by file type.
- A domain model that does not import React, and is not just your API response types renamed. If the wire format and the domain model differ, map between them at a deliberate boundary.
- API access behind an adapter. Components do not call `fetch` directly.
- The same ubiquitous language as the backend. A reversal is a reversal in both places.

Keep it small. Two features, done with real boundaries, is the whole point — there are no marks for a third.

### 7. Testing

Unit tests for domain logic, integration tests for the API, tests for the Oban jobs, and tests for the concurrency and idempotency behaviour below. All green, all runnable with no external services.

---

## Scenarios your solution must handle

1. **Concurrent awards.** Two awards from the same buyer arrive at once, and together they exceed the prepaid balance.
2. **Insufficient balance.** A single award exceeds what the buyer has prepaid.
3. **Concurrent reversals.** Two reversals of the same award arrive at once.
4. **Idempotency.** The same award request is retried with the same idempotency key — and separately, with the same key but a *different* payload.
5. **Over-reversal.** A reversal is requested for more than the award has left.
6. **Rate change mid-period.** Two awards in the same period at two different rates. The statement reflects each at its own rate.
7. **Historical reproducibility.** A statement for a closed period is requested again after the buyer's rate has since changed. It must produce identical figures.
8. **An external call times out.** Something you depend on stops responding mid-operation and you cannot tell whether it took effect.
9. **Notifier down.** The notification service is unavailable when a statement is generated.
10. **Figures agree.** A statement contains entries at a rate that produces fractional cents. Every figure the buyer sees in the UI matches the ledger exactly.

---

## Technical constraints

- Phoenix (API-only) on Elixir
- PostgreSQL, Ecto
- Oban for background jobs
- Behaviours for all external dependencies
- React 19 + TypeScript for the frontend
- Docker setup is welcome but optional

---

## What your repository must contain

### Commit history we can read

**Do not submit one commit, or two.** We want to see the system arrive one feature at a time — that history is how we understand the order you worked in and how you broke the problem down.

Work however you normally do. Feature branches with several commits each, squash-merged into the trunk, is completely fine. What is not fine is a single "initial commit" containing a finished system.

### An agent instruction file

Whichever you actually used — `CLAUDE.md` **or** `AGENTS.md` — committed to the repo. The conventions you hand your tooling tell us how you think about consistency, and we will read it as carefully as we read the code.

### Documentation

Beyond the README, a `docs/` directory covering the things your code cannot state for itself: why your context boundaries fall where they do, the domain rules and invariants that hold across the system rather than inside one module, and anything a newcomer would otherwise have to work out by reading everything.

Two conventions we hold to, and would like to see here:

- **Documentation changes in the same commit as the code it describes.** Not batched at the end.
- **Write it so that a person or an AI agent picking up this repo can work in it without guessing**, and can check its claims cheaply rather than taking them on trust.

Two or three documents that earn their place. Not twenty.

### `DECISIONS.md`

A record of the decisions you made while building this. Cover:

- **The assumptions you made**, and what you were deciding between.
- **The questions this brief does not answer** that you had to resolve yourself, and how you resolved each one.
- **At least two points where you changed direction** — what the first approach was, why you moved off it, and the commit where that happened.

We will discuss this document with you on the call.

### `README.md`

- Setup and how to run the tests
- API documentation or worked examples
- Architecture: your context boundaries and why they fall where they do
- Your mocking strategy and what is mocked, and why
- Trade-offs you made and what you would do differently with more time

---

## What we are not grading

**Volume.** A smaller system with sharp boundaries and honest documentation beats a large one every time. With AI it costs you nothing to generate fifteen thousand lines, and we will not be impressed by them.

**Production-readiness.** Do not build auth, multi-tenancy, observability or a deployment pipeline unless it genuinely serves the brief. Make reasonable assumptions and write them down instead.

---

## Time

We expect this to take **one to two focused days**. You have **ten calendar days** from receipt.

If you find yourself well past that, stop and write up what you would have done in `DECISIONS.md` — knowing where to stop is also a signal, and a well-reasoned gap costs you far less than a rushed implementation.

---

## The call

A 60-minute session after submission. You will walk us through the system and your reasoning, and we will work through a change to it together, using your tooling, live. Nothing to prepare for that beyond knowing your own codebase.

---

Make reasonable assumptions wherever you need to — just document them. Good luck.
