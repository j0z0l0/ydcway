# AGENTS.md — ydcway AI Development Rules

## 1. Project Identity

Project: ydcway  
Product: Cross-platform network node management client  
Platforms: Android and Windows  
UI: Flutter  
Native integration: Kotlin on Android, C++ on Windows  
Architecture: Client-first, modular, engine-agnostic

This is a long-term software project. Do not optimize for short-lived prototypes at the expense of maintainability, security, or architecture.

## 2. Mandatory Reading

Before modifying code, read:

1. docs/PRD.md
2. docs/TAD.md
3. docs/DATABASE.md
4. docs/ROADMAP.md
5. docs/SECURITY.md
6. Relevant documents under docs/ADR/

If any required document does not exist, report it. Do not silently invent project decisions.

## 3. Core Architecture Rules

- Flutter owns UI and cross-platform business logic.
- Native Android code owns Android VPN system integration.
- Native Windows code owns Windows service and TUN integration.
- Network engines must be accessed through EngineAdapter.
- UI must never directly manage engine processes.
- Domain models must not depend on platform-specific implementations.
- Node configuration parsing must be separated from engine execution.
- Local-first functionality must work without a ydcway backend.
- All platform-specific behavior must be documented.

## 4. Security Rules

- Never commit credentials, subscription URLs containing secrets, private keys, or production tokens.
- Never write credentials into ordinary logs.
- Never execute scripts from imported node configurations.
- Validate imported configuration before activation.
- Apply SSRF protection to any server-side URL fetching.
- Do not treat an unknown node as trusted.
- Keep availability scoring separate from risk assessment.
- Do not expose the user's device as a public proxy exit.
- Do not collect browsing content.
- Do not make absolute security or anonymity claims.

## 5. Open-source License Rules

Before adding a dependency:

1. Identify the exact repository and version.
2. Inspect its license.
3. Inspect transitive dependencies.
4. Check binary distribution conditions.
5. Check trademarks and additional clauses.
6. Record the result in licenses/THIRD_PARTY_NOTICES.md.
7. Record the dependency in licenses/dependency_inventory.csv.

Do not assume that an MIT core makes the entire dependency tree MIT.

Do not copy GPL client application code into ydcway without an explicit license compatibility decision.

When license status is unclear, stop and report. Do not silently add the dependency.

## 6. Coding Rules

- Prefer small, focused changes.
- Do not rewrite unrelated files.
- Do not introduce unnecessary dependencies.
- Follow existing naming and formatting conventions.
- Use typed models and explicit error handling.
- Avoid hard-coded secrets and environment-specific paths.
- Add tests for business logic.
- Add platform tests for native integrations.
- Update documentation when architecture or behavior changes.

## 7. Required Workflow

For every task:

1. Read relevant documentation.
2. Inspect the current repository state.
3. Explain the implementation plan.
4. Identify files to be created or modified.
5. Implement only the requested scope.
6. Run relevant tests and static checks.
7. Review the diff.
8. Report results and limitations.
9. Update documentation if necessary.

Never claim a test passed unless it was actually executed and its result was observed.

## 8. Task Boundaries

Do not independently:

- Change product scope.
- Change database architecture.
- Replace the selected engine.
- Add a backend requirement to a local-first feature.
- Change license policy.
- Deploy to a production server.
- Introduce new infrastructure.
- Run anything on GitHub (Actions/CI). GitHub is for version management only; every workflow stays manual-dispatch and all builds/tests run locally.

Propose an Architecture Decision Record (ADR) when a change affects a major architectural decision.

## 9. Completion Report

Every completed task must report:

- Task ID.
- Summary.
- Files created.
- Files modified.
- Dependencies added or removed.
- Tests executed.
- Actual test results.
- License impact.
- Security impact.
- Known limitations.
- Recommended next task.

A task is not complete merely because code has been generated.
