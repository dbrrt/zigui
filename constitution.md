<!--
Sync Impact Report
Version change: [template] → 1.0.0
Modified principles: n/a (initial ratification)
Added sections: Core Principles (5), Testing Standards, Development Workflow, Governance
Removed sections: none
Follow-up TODOs: TODO(RATIFICATION_DATE) — no prior constitution existed; ratification date set to
  the date this document was first adopted (today), since no earlier date is recorded in repo history.
-->

# zigui Constitution

## Core Principles

### I. Backend-Agnostic Public API
The public API surface (`src/zigui.zig`, `src/app.zig`, `src/window.zig`, `src/widget.zig`,
`src/event.zig`, `src/geometry.zig`) MUST NOT leak backend-specific types, imports, or behavior.
All platform-specific code lives behind the backend contract defined in `src/backend/backend.zig`.
A widget or feature that requires reaching into a specific backend from public API code is a
design defect, not an acceptable shortcut.
Rationale: this is what lets one widget tree run unmodified against headless, GTK4, and future
Win32/Cocoa backends; leaking backend types defeats the toolkit's reason for existing.

### II. Headless-First, Every Feature Tested Without a Display
The headless backend (`src/backend/headless.zig`) is the default backend and the one CI and
`zig build test` exercise. Every new widget, property, or interaction MUST work correctly and be
covered by tests against the headless backend before it is considered done. Native backends
(GTK4, Win32, Cocoa) are peers realizing the same contract — a feature is not "finished" because
it works on GTK4 if it doesn't also work headless.
Rationale: headless testing requires no OS/GUI dependencies, runs anywhere, and is the only way to
verify widget logic deterministically in CI.

### III. State/Event Convention (NON-NEGOTIABLE)
Every interactive widget MUST follow the state and event convention documented in the README:
- The Zig-side field is the source of truth; reads (`.value`, `.checked`, etc.) never cross into
  the backend.
- `setX` updates the field and pushes to the native peer, and MUST NOT fire the change callback —
  a programmatic update is not a user edit.
- `notifyX` is called by a backend from a native signal: it records the new state and fires the
  callback. A value equal to the current one MUST be dropped, because native toolkits emit change
  signals while realizing a widget.
- Simulation helpers (`click`, `toggle`, `select`, `slide`, `typeText`) MUST go through `notifyX`,
  so tests exercise the same path a real user would.
Rationale: this convention is what makes headless simulation and real backend behavior
indistinguishable to calling code; deviating from it silently breaks that guarantee.

### IV. Simplicity and No Speculative Abstraction (YAGNI)
Do not add configuration, abstraction layers, or generality beyond what a current, concrete
feature needs. Stub backends (`win32.zig`, `cocoa.zig`) remain explicit stubs — no half-finished
platform code is merged; a backend is either absent or implements the full contract for the
surface it claims to support.
Rationale: this toolkit is small enough that premature abstraction costs more than the flexibility
it buys, and half-implemented backends are worse than none because they fail silently.

### V. Idiomatic, Explicit Zig
Backend selection happens at comptime (`-Dbackend=...`); widget trees are allocated from an arena
owned by `App`, not ad hoc allocations; there is no hidden global mutable state. New code MUST
follow these existing patterns rather than introducing parallel mechanisms (e.g. a second
allocation strategy, or runtime backend dispatch).
Rationale: consistency with the existing comptime/arena design keeps the codebase's memory model
and build-time backend selection easy to reason about as it grows.

## Testing Standards

- `zig build test` against the headless backend is the required correctness gate for every
  change; it MUST pass before work is considered complete.
- `just check` (fmt-check + test + build) is what CI runs and MUST pass before a change is
  considered mergeable.
- New widgets or properties MUST ship with headless tests exercising both `setX` (no callback)
  and `notifyX`/simulation-helper (callback fires, equal-value drop) paths, per Principle III.
- Manual verification against a real backend (e.g. GTK4 rendering) is encouraged for new widgets
  but is supplementary to, never a substitute for, headless test coverage.

## Development Workflow

- `README.md`'s Roadmap section tracks high-level, cross-cutting milestones for the project.
- Feature-level work is planned and tracked as specs under `.specify/` (via `/speckit-specify`,
  `/speckit-plan`, `/speckit-tasks`) rather than as ad hoc TODO comments in source.
- A spec's plan and tasks MUST be consistent with the Core Principles above; where a spec would
  require deviating from a principle, the deviation MUST be called out explicitly and justified in
  the plan's Complexity Tracking, not silently implemented.

## Governance

This constitution supersedes ad hoc conventions where the two conflict. Amendments are made via
`/speckit-constitution`, MUST update the Sync Impact Report at the top of this file, and MUST
follow semantic versioning for the constitution itself:
- MAJOR: backward-incompatible principle removal or redefinition.
- MINOR: a new principle or materially expanded section added.
- PATCH: wording, clarification, or non-semantic fixes.

Every `/speckit-plan` MUST include a Constitution Check that verifies the plan against these
principles before implementation tasks are generated. Complexity or deviation from a principle
must be justified in that plan, not merged unremarked.

**Version**: 1.0.0 | **Ratified**: 2026-09-20 | **Last Amended**: 2026-09-20
