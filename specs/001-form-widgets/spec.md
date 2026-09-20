# Feature Specification: Additional Form Widgets

**Feature Branch**: `001-form-widgets`

**Created**: 2026-09-20

**Status**: Draft

**Input**: User description: "Multi-line text area, radio groups, date picker (README roadmap)"

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Multi-line text entry (Priority: P1)

An application developer building a form with zigui needs a field for free-form text longer than
a single line (e.g. a comment or description), which `TextInput` cannot represent.

**Why this priority**: The existing `Form` example already needs this to cover realistic forms;
it is the most requested and most-used of the three widgets, and the simplest to build since it
reuses the existing text-state convention.

**Independent Test**: Build a window with a `TextArea`, `typeText` several lines into it including
a newline, and assert `.value` reflects the multi-line content; verify it renders under the
headless backend without a display.

**Acceptance Scenarios**:

1. **Given** a `TextArea` with an empty value, **When** the developer calls `.typeText("a\nb")`,
   **Then** `.value` equals `"a\nb"` and `on_change` fires once with that value.
2. **Given** a `TextArea` with `.value` set via `setText`, **When** the widget is realized on the
   GTK4 backend, **Then** it renders as a `GtkTextView` showing the current value.

---

### User Story 2 - Mutually exclusive choice via radio group (Priority: P2)

An application developer needs the user to pick exactly one option from a small, fully-visible
set (e.g. a shipping method), where a `Dropdown` hides the options and a set of independent
`Checkbox`es cannot enforce mutual exclusion.

**Why this priority**: Common in real forms and not expressible correctly today by combining
existing widgets, but slightly more involved than `TextArea` because it introduces a
multi-native-peer widget (one native radio button per option).

**Independent Test**: Build a `RadioGroup` with 3 options, `select` option 2, assert `.selected`
is 1 (0-indexed) and that `on_change` fired exactly once; `select` the already-selected option
again and assert `on_change` does not fire again.

**Acceptance Scenarios**:

1. **Given** a `RadioGroup` with options `["A", "B", "C"]` and no initial selection, **When** the
   developer calls `.select(1)`, **Then** `.selected` equals `1` and `on_change` fires with `1`.
2. **Given** a `RadioGroup` with `.selected == 1`, **When** a native radio signal reports option 1
   selected again, **Then** `on_change` does not fire (equal-value drop, per the widget
   state/event convention).
3. **Given** a `RadioGroup` realized on GTK4, **When** rendered, **Then** exactly one native
   radio button in the group is shown checked, matching `.selected`.

---

### User Story 3 - Date entry via date picker (Priority: P3)

An application developer needs the user to enter a calendar date (e.g. a birth date or a
deadline) with a widget that constrains input to valid dates rather than free text.

**Why this priority**: Least commonly needed of the three in typical forms, and the most complex
to implement (date parsing/formatting, no single obvious GTK4 native peer to standardize on), so
it is sequenced last and can slip without blocking the other two.

**Independent Test**: Build a `DatePicker`, call `.setDate(2026, 9, 20)`, assert `.year`/`.month`/
`.day` read back the same values, then simulate a user pick of a different date and assert
`on_change` fires with the new date and not the old one.

**Acceptance Scenarios**:

1. **Given** a `DatePicker` with no date set, **When** the developer calls
   `.setDate(2026, 9, 20)`, **Then** the widget's date fields equal `(2026, 9, 20)` and
   `on_change` does not fire.
2. **Given** a `DatePicker` showing `(2026, 9, 20)`, **When** the user picks `(2026, 9, 21)` via
   the native control, **Then** `on_change` fires once with `(2026, 9, 21)`.
3. **Given** a `DatePicker`, **When** an out-of-range date is requested (e.g. day 31 in a 30-day
   month, or day 0), **Then** the widget rejects the value and keeps its previous date.

### Edge Cases

- What happens when a `RadioGroup` is constructed with zero options? (Must not crash; `.selected`
  has no valid index — treat as "no selection", `select` on it is a no-op.)
- What happens when `TextArea` content contains characters not representable by the backend's
  native text widget (e.g. control characters)? (They are passed through as-is; no toolkit-level
  sanitization is performed, consistent with `TextInput` today.)
- What happens when `DatePicker.setDate` is called with a syntactically invalid calendar date
  (e.g. Feb 30)? (Rejected, current date unchanged, per Acceptance Scenario 3 above.)
- What happens to any of these three widgets under the headless backend, which has no real UI?
  (They behave identically to other headless widgets today: state changes are tracked without a
  native peer; simulation helpers still drive `notifyX` so tests exercise real logic.)

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The toolkit MUST provide a `TextArea` widget whose `.value` field holds the current
  multi-line text and supports embedded newlines.
- **FR-002**: `TextArea` MUST follow the existing state/event convention: `setText` updates state
  and the native peer without firing `on_change`; `typeText`/native input calls `notifyText`,
  which fires `on_change` only when the new value differs from the current one.
- **FR-003**: The toolkit MUST provide a `RadioGroup` widget constructed from a list of option
  labels, exposing `.selected` as the index of the chosen option (or "none" when empty/unset).
- **FR-004**: `RadioGroup` MUST enforce that at most one option is selected at a time; selecting
  a new option MUST implicitly deselect the previous one on both toolkit state and, once
  realized, the native peer.
- **FR-005**: `RadioGroup` MUST follow the state/event convention: `select` (setter) does not
  fire `on_change`; a native selection change calls `notifySelected`, which fires `on_change` only
  on an actual change.
- **FR-006**: The toolkit MUST provide a `DatePicker` widget exposing the current date as
  year/month/day fields (or an equivalent single date value), readable without crossing into the
  backend.
- **FR-007**: `DatePicker` MUST follow the state/event convention (`setDate` vs. `notifyDate`) and
  MUST reject syntactically invalid calendar dates by leaving the current date unchanged.
- **FR-008**: All three widgets MUST work fully (construction, state reads/writes, simulation
  helpers, callback firing) against the headless backend without any OS/GUI dependency.
- **FR-009**: All three widgets MUST render on the GTK4 backend using an appropriate native peer
  (`GtkTextView` for `TextArea`; a `GtkCheckButton` group or `GtkBox` of radio buttons for
  `RadioGroup`; `GtkCalendar` or equivalent for `DatePicker`).
- **FR-010**: Win32 and Cocoa backends remain stubs for these widgets, consistent with their
  current stub status for existing widgets (Constitution Principle IV) — no partial
  implementation is introduced there as part of this feature.

### Key Entities

- **TextArea**: multi-line text field; state is a UTF-8 string value, same shape as `TextInput`
  but without the `.password` masking concept.
- **RadioGroup**: a set of mutually exclusive options with one selected index (or none); analogous
  to `Dropdown` in shape but always fully visible.
- **DatePicker**: a single calendar date (year, month, day) with validity constraints.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A developer can add a multi-line text field, a mutually-exclusive choice, or a date
  field to a form using one widget constructor call each, with no manual wiring of multiple
  existing widgets to fake the behavior.
- **SC-002**: All three widgets pass headless tests covering both programmatic (`setX`) and
  simulated-user (`notifyX`/helper) paths, with 100% of those paths covered by `zig build test`.
- **SC-003**: `just check` continues to pass after the widgets are added, with no regression to
  existing widgets' tests.
- **SC-004**: The `Form` example demonstrates all three new widgets alongside the existing ones,
  visually verified once on the GTK4 backend.

## Assumptions

- "Radio group" means a single-selection set of visually distinct options, not a `Dropdown`
  restyled; it is a new widget type, not a variant flag on an existing one.
- `DatePicker` represents a plain calendar date only (no time-of-day component) — time pickers are
  out of scope for this feature.
- Locale-specific date formatting/display (e.g. `MM/DD/YYYY` vs `DD.MM.YYYY`) is deferred to the
  backend's native widget default; the toolkit's public API works in year/month/day integers only.
- Win32/Cocoa peers for these widgets are out of scope until those backends themselves move past
  stub status (tracked separately; see the native-backend-parity feature).
