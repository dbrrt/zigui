# Feature Specification: Enable/Disable and Validation Styling

**Feature Branch**: `003-widget-state-styling`

**Created**: 2026-09-20

**Status**: Draft

**Input**: User description: "Enable/disable and validation styling on widgets (README roadmap)"

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Disable a widget to prevent interaction (Priority: P1)

An application developer wants to prevent the user from interacting with a widget in certain
states (e.g. a submit button while a form is invalid, or a field that depends on another field
not yet filled in), without removing it from the layout.

**Why this priority**: This is the more fundamental of the two capabilities — disabling is a
binary on/off toggle needed by nearly every non-trivial form, whereas validation styling is a
visual refinement on top of a form that already validates (as `examples/form.zig` already does
in behavior, just not visually).

**Independent Test**: Build a `Button`, call `.setEnabled(false)`, and assert `.enabled` is
`false`, that `on_click` does not fire when `click()` is simulated while disabled, and that the
native peer (GTK4) renders in its disabled visual state.

**Acceptance Scenarios**:

1. **Given** an enabled `Button` with `on_click` set, **When** the developer calls
   `.setEnabled(false)` and then simulates `.click()`, **Then** `on_click` does NOT fire.
2. **Given** a disabled `TextInput`, **When** `.typeText(...)` is simulated, **Then** `.value`
   does not change and `on_change` does not fire.
3. **Given** any interactive widget re-enabled via `.setEnabled(true)`, **When** the user
   interacts with it, **Then** it behaves exactly as an always-enabled widget of the same type.
4. **Given** a disabled widget realized on GTK4, **When** rendered, **Then** it visually appears
   disabled (matching native GTK4 disabled-state styling) and cannot be focused/edited by mouse
   or keyboard.

---

### User Story 2 - Show validation state on a field (Priority: P2)

An application developer wants to visually flag a field as invalid (e.g. a required field left
empty, an email field with a malformed address) so the user notices without reading a separate
error label, complementing patterns like the one in `examples/form.zig`.

**Why this priority**: Builds on the existing convention that validation logic lives in the
developer's own code (see `examples/form.zig`); this feature only adds a way to reflect that
existing pass/fail result visually, so it is scoped smaller and sequenced after enable/disable.

**Independent Test**: Build a `TextInput`, call `.setValid(false)`, assert `.valid` is `false`
and the native peer (GTK4) shows an invalid visual indicator (e.g. an error style class); call
`.setValid(true)` and assert the indicator clears.

**Acceptance Scenarios**:

1. **Given** a `TextInput` with default (valid) state, **When** the developer calls
   `.setValid(false)`, **Then** `.valid` is `false` and, once realized, the native peer shows a
   visually distinct invalid style.
2. **Given** a `TextInput` marked invalid, **When** the developer calls `.setValid(true)`,
   **Then** `.valid` is `true` and the native peer's invalid styling is cleared.
3. **Given** a widget's validity state, **When** the user edits its value (fires `on_change`),
   **Then** the validity flag is left unchanged by the toolkit itself — the developer's own
   `on_change` handler is responsible for calling `setValid` again, since only the developer
   knows the current validation rule.

### Edge Cases

- What happens when `setEnabled(false)` is called on a widget with no interactive affordance
  (e.g. `Label`)? (Accepted as a no-op distinguishing flag with no visible behavior change, since
  `Label` has no interaction to disable — kept simple rather than restricting the API to a subset
  of widget types.)
- What happens when a disabled widget's value is changed programmatically via `setX` (not user
  interaction)? (Allowed — disabling only blocks user-driven `notifyX` interaction paths, not the
  developer's own state updates.)
- What happens to a `RadioGroup`/`Dropdown` when disabled — are individual options disabled or
  the whole widget? (The whole widget is disabled as one unit; per-option enable/disable is out
  of scope.)
- What happens when `setValid` is called on a non-input widget like `Button` or `Box`? (Validity
  is only meaningful on widgets that hold a user-entered value; calling it on a widget without
  that concept is out of scope / not exposed on those widget types' APIs.)

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Every interactive widget (`Button`, `TextInput`, `Checkbox`, `Dropdown`, `Slider`,
  and the widgets added by the form-widgets feature) MUST expose an `.enabled` field, defaulting
  to `true`, settable via `setEnabled`.
- **FR-002**: While `.enabled` is `false`, simulated or native user interaction MUST NOT change
  the widget's state or fire its change/click callback; programmatic `setX` calls remain
  unaffected by the enabled flag.
- **FR-003**: `setEnabled` MUST follow the existing state/event convention shape: it updates state
  and pushes to the native peer, and does not itself fire any callback.
- **FR-004**: On the GTK4 backend, a disabled widget MUST use the native toolkit's disabled
  rendering and input-blocking (e.g. `gtk_widget_set_sensitive`), so keyboard/mouse interaction is
  blocked at the OS level, not only at the zigui logic level.
- **FR-005**: Widgets that hold a user-entered value (`TextInput`, and the form widgets added by
  the form-widgets feature) MUST expose a `.valid` field, defaulting to `true`, settable via
  `setValid`.
- **FR-006**: The toolkit MUST NOT compute validity itself; `.valid` is only ever set explicitly
  by the developer's own code, consistent with the existing manual-validation pattern in
  `examples/form.zig`.
- **FR-007**: On the GTK4 backend, `.valid == false` MUST apply a visually distinct style (e.g. a
  CSS error class) to the native peer, cleared when `.valid` returns to `true`.
- **FR-008**: Both `.enabled` and `.valid` MUST work fully under the headless backend (state reads
  and blocked-interaction behavior are testable without any native peer).

### Key Entities

- **Enabled state**: boolean flag on interactive widgets gating whether user interaction is
  accepted.
- **Validity state**: boolean flag on value-holding widgets purely for visual feedback, set only
  by developer code.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A developer can disable any interactive widget and be guaranteed no user interaction
  reaches their callbacks while disabled, verified by headless tests for every existing
  interactive widget type.
- **SC-002**: A developer can mark a field invalid and see a visibly distinct style on the GTK4
  backend, verified once visually.
- **SC-003**: `examples/form.zig` is updated to disable the submit button while any field is
  invalid and to mark invalid fields using `.setValid(false)`, demonstrating both capabilities
  together.
- **SC-004**: `just check` continues to pass with no regression to existing widget behavior.

## Assumptions

- "Validation styling" means a visual state flag the developer sets manually, not an automatic
  validation engine (e.g. required/regex rules) built into the toolkit — that would be a much
  larger feature and is explicitly out of scope here.
- `.enabled` and `.valid` are independent flags; a widget can be disabled and invalid at the same
  time, and the backend renders both states without one overriding the other.
- Win32/Cocoa peers for these flags are out of scope until those backends move past stub status,
  consistent with the form-widgets feature's assumption.
