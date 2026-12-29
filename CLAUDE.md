# PointsBank — Engineering and Agent Instructions

## 1. Project Overview

PointsBank is a prepaid loyalty programme points bank.

The programme maintains buyer prepaid EUR balances and member loyalty points balances through an immutable double-entry ledger.

The project is a technical assessment for a Full Stack Engineer position with an Elixir backend focus.

The original assignment is the authoritative source of requirements. Read it carefully before making architectural or implementation decisions.

Prioritize domain correctness, financial integrity, architectural clarity, maintainability, and testability over feature volume.

## 2. Technology Stack

### Backend
- Elixir
- Phoenix API-only
- PostgreSQL
- Ecto
- Oban
- Decimal
- ExUnit
- Mox
- StreamData where property-based testing adds meaningful value

### Frontend
- React 19
- TypeScript with strict mode
- Vite
- TanStack Query
- React Hook Form and Zod where appropriate
- Tailwind CSS
- Vitest and React Testing Library

### Infrastructure
- Docker and Docker Compose
- Separate development and production configurations
- Mailpit for local email testing
- Git and GitHub

Use compatible stable dependency versions and commit dependency lockfiles.

Do not introduce additional dependencies without a clear justification.

## 3. General Coding Rules

- Architecture must be clear, correct, consistent, and easy to understand.
- Organize the project around business domains and meaningful responsibilities.
- Write clean, logical, optimized, maintainable, and high-quality code.
- Prefer readable code over clever or unnecessarily compact implementations.
- Use accurate, descriptive, and consistent names for directories, files, modules, functions, variables, types, and database objects.
- Follow DRY, KISS, and YAGNI principles.
- Avoid premature abstractions and premature optimization.
- Avoid duplicated business logic.
- Do not abstract unrelated behavior merely because it looks similar.
- Keep functions focused on a single meaningful responsibility.
- Use explicit contracts and predictable return values.
- Prefer composition over unnecessary abstraction.
- Avoid magic numbers and unexplained constants.
- Handle errors explicitly.
- Remove unused imports, dependencies, functions, files, and dead code.
- Add comments only where they explain non-obvious reasoning, invariants, or trade-offs.
- Follow idiomatic Elixir and TypeScript conventions rather than importing patterns from unrelated languages.
- Optimize for correctness first, readability second, and measurable performance where necessary.

## 4. Naming Conventions

### Elixir
- Modules: PascalCase.
- Functions and variables: snake_case.
- Files and directories: snake_case.
- Predicate functions should use the conventional question-mark suffix where appropriate.
- Use bang functions only where raising on failure is intentional.

### TypeScript and React
- React components, types, and interfaces: PascalCase.
- Functions and variables: camelCase.
- React hooks: use-prefixed camelCase.
- React component filenames: PascalCase.tsx.
- Non-component filenames: consistent camelCase or kebab-case.
- Feature directories: lowercase, domain-oriented names.

### PostgreSQL
- Tables and columns: snake_case.
- Use consistent primary key and foreign key conventions.
- Monetary fields must clearly identify their unit, such as amount_cents.
- Avoid ambiguous financial terminology.

Use the same ubiquitous domain language throughout the backend, frontend, database, API, tests, and documentation.

## 5. Architecture

Use a domain-driven modular monolith with Phoenix contexts.

Proposed bounded contexts:

- Partners: buyers and effective-dated pricing.
- Membership: member identity and membership-number resolution.
- Ledger: accounts, journals, postings, top-ups, and derived balances.
- Issuance: awards and reversals.
- Reporting: statements, reconciliation, and notification workflows.

Validate these boundaries against the assignment before implementation.

Contexts communicate through explicit public interfaces.

A context must not directly query or modify another context's private persistence schemas.

Use a functional core and imperative shell:

- Pure domain modules contain business rules and financial calculations.
- Application workflows coordinate transactions and side effects.
- Persistence modules handle database operations.
- External integrations sit behind ports and adapters.
- Phoenix controllers handle HTTP translation only.

Domain modules must not depend on Phoenix, Ecto persistence, HTTP clients, background job infrastructure, or system time.

Do not create a generic services directory.

Do not introduce unnecessary repository interfaces, factories, dependency injection frameworks, or excessive architectural layers.

## 6. Financial Invariants

These rules are non-negotiable:

- The ledger is the source of truth for all financial balances and statement figures.
- Monetary value and points are distinct units.
- Every journal balances independently within each unit.
- Financial journals and postings are append-only.
- Awards transfer monetary liability from the buyer to the member.
- Awards do not increase total monetary obligations.
- Buyer prepaid balances must never become negative.
- Member points balances must never become negative.
- Awards and reversals must be atomic.
- Reversals must reference the original award.
- Cumulative reversed points must not exceed the original awarded points.
- A full reversal must refund exactly the original charged amount.
- Historical transactions must never be repriced using current rates.
- Never use floating-point arithmetic for authoritative financial calculations.

Use integer cents for monetary postings and integer quantities for points.

Use Decimal for effective-dated prices and exact financial calculations.

Define and document a deterministic rounding policy.

Use cumulative proportional allocation for partial reversal refunds so rounding differences cannot accumulate beyond the original award cost.

Explicitly handle zero-cent awards and zero-cent partial refunds without creating invalid zero-amount postings.

## 7. Transactions, Concurrency, and Idempotency

Use PostgreSQL transactions and appropriate database constraints.

Use Ecto.Multi or explicit transactions where multiple writes must succeed atomically.

Use pessimistic row locking where necessary to protect financial invariants.

All operations modifying the same buyer's prepaid balance must follow the same locking protocol.

Define and document a consistent lock acquisition order.

Protect idempotency keys with database uniqueness constraints.

Identical requests using the same key must not create duplicate financial operations.

The same key with a different payload must produce a conflict.

Persist successful idempotency outcomes atomically with their financial operation.

Never perform external network calls inside financial database transactions.

Test concurrency using independent database connections.

## 8. External Dependencies

All external services must sit behind Elixir behaviours.

Provide real adapters and test doubles.

Tests must not require external services to be reachable.

Use Oban for durable background processing.

Define retry policies explicitly.

Distinguish transient failures, permanent failures, and ambiguous timeouts.

Do not claim exactly-once external delivery unless the external provider actually guarantees it.

## 9. Frontend Architecture

Use feature-oriented, domain-driven organization.

The frontend contains only two business features:

- Awards, including reversals.
- Statements.

Domain modules must not import React or depend on HTTP response formats.

Map API DTOs to domain models at an explicit boundary.

React components must not call fetch directly.

Use API adapters and meaningful domain functions.

Use strict TypeScript and avoid any unless there is an exceptional, documented reason.

Handle loading, empty, success, validation, and error states.

Keep financial calculations authoritative on the backend.

Do not independently recalculate statement figures in the UI.

Keep the interface professional, accessible, responsive, and minimal.

## 10. Docker and Environment Configuration

Use the following root-level files:

- compose.yml: production-oriented base configuration.
- compose.override.yml: development overrides.
- backend/Dockerfile.
- frontend/Dockerfile.
- .env.example.
- Appropriate .dockerignore files.

Production-oriented configuration must use optimized builds, environment-based configuration, persistent PostgreSQL storage, and appropriate health checks.

Development overrides must support source-code mounting, hot reload, development dependencies, and Mailpit.

Compose loads compose.override.yml automatically, so `docker compose watch` starts development. Production requires COMPOSE_FILE=compose.yml in .env, or `docker compose -f compose.yml`.

Do not hardcode credentials or commit secrets.

Keep production configuration appropriate for this assessment. Do not introduce cloud infrastructure, Kubernetes, deployment pipelines, or unnecessary operational complexity.

## 11. Testing

Use tests to demonstrate behavior rather than implementation details.

Required coverage:

- Pure domain logic.
- Ledger balancing and financial invariants.
- API integration.
- Database transactions and rollback.
- Concurrent awards.
- Concurrent reversals.
- Idempotency and conflicting payloads.
- Effective-dated pricing.
- Historical statement reproducibility.
- Fractional-cent rounding.
- Oban reconciliation and notification workers.
- External dependency failures.
- Frontend domain logic and critical user interactions.

Use property-based testing for financial calculations where it adds meaningful confidence.

Do not mock PostgreSQL in tests intended to prove transaction safety.

Do not weaken tests to make incorrect implementations pass.

## 12. Documentation

Maintain:

- README.md
- DECISIONS.md
- docs/architecture.md
- docs/domain-invariants.md
- docs/testing-strategy.md

Keep documentation concise, accurate, and synchronized with the implementation.

Update documentation in the same commit as the code it describes.

Record unresolved requirements, assumptions, alternatives, and trade-offs.

Record genuine changes in direction during development, including the reason and relevant commit.

Never fabricate decision history or test results.

## 13. Development Workflow

For each development phase:

1. Inspect the current repository and assignment.
2. Identify the relevant requirements and existing architecture.
3. Propose a concise implementation plan.
4. Identify risks and ambiguities.
5. Implement only the approved scope.
6. Write and execute relevant tests.
7. Review code quality, correctness, and architecture.
8. Update related documentation.
9. Summarize changes, verification results, and remaining limitations.
10. Suggest a meaningful Git commit message.

Do not proceed into the next phase without approval.

Do not make unrelated changes.

Do not overwrite existing working code unnecessarily.

Do not create commits, push changes, or publish the repository without approval.

Never claim that tests passed unless they were actually executed successfully.

## 14. Scope Boundaries

Do not implement:

- Point redemption.
- Member-to-member transfers.
- Postpaid accounts.
- Credit facilities.
- Authentication or authorization.
- Multi-tenancy infrastructure.
- Microservices.
- Kafka or Redis.
- Kubernetes.
- Unnecessary observability platforms.
- Additional frontend business features.

Prefer a small, correct, understandable implementation over a large generated system.