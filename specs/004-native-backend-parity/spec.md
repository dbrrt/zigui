# Feature Specification: Native Backend Parity (Win32, Cocoa, Auto)

**Feature Branch**: `004-native-backend-parity`

**Created**: 2026-09-20

**Status**: Draft

**Input**: User description: "auto backend resolving per-OS once win32/cocoa exist; Win32 backend
(RegisterClassW / CreateWindowExW / GetMessageW loop); Cocoa backend (objc runtime) (README
roadmap)"

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Run a zigui app natively on Windows (Priority: P1)

An application developer targeting Windows builds their existing zigui app (written once against
the backend-agnostic widget API) and gets a native Win32 window with real native controls, instead
of being limited to Linux (GTK4) or headless.

**Why this priority**: Win32 is sequenced first because it unblocks the largest additional
audience (Windows desktop users) and because its native controls (standard Win32 common controls)
map closely to the widget set zigui already defines, making it the more tractable of the two
remaining real backends to bring to parity.

**Independent Test**: Build `examples/form.zig` with the Win32 backend selected at build time on
a Windows host, run it, and confirm every widget in the form (label, text input, password input,
checkbox, dropdown, slider, box, form grid) appears and responds to real mouse/keyboard input.

**Acceptance Scenarios**:

1. **Given** the project built with the Win32 backend, **When** `app.run()` is called, **Then**
   a native window opens using `RegisterClassW`/`CreateWindowExW`, and the process' message loop
   (`GetMessageW`) drives the app until the window is closed.
2. **Given** any widget type in the existing widget set, **When** the tree is realized on Win32,
   **Then** it appears as the corresponding native Win32 common control and its `setX`/`notifyX`
   behavior matches the GTK4 backend's observable behavior (same value read back, same callback
   firing rules).
3. **Given** the existing headless test suite, **When** run unmodified, **Then** it still passes
   (Win32-specific code is additive and does not change headless behavior).

---

### User Story 2 - Run a zigui app natively on macOS (Priority: P2)

An application developer targeting macOS builds their app with the Cocoa backend and gets a
native macOS window with real AppKit controls.

**Why this priority**: Sequenced after Win32 because it requires bridging through the Objective-C
runtime from Zig, which is a materially different integration technique than Win32's C API, so it
benefits from the widget-to-backend-contract patterns already proven out by Win32 first.

**Independent Test**: Build `examples/form.zig` with the Cocoa backend selected at build time on a
macOS host, run it, and confirm every widget appears and responds to real mouse/keyboard input.

**Acceptance Scenarios**:

1. **Given** the project built with the Cocoa backend, **When** `app.run()` is called, **Then** a
   native `NSWindow` opens via the Objective-C runtime and the app's run loop drives the app until
   the window is closed.
2. **Given** any widget type in the existing widget set, **When** the tree is realized on Cocoa,
   **Then** it appears as the corresponding native AppKit control with matching `setX`/`notifyX`
   behavior to the GTK4 backend.
3. **Given** the existing headless test suite, **When** run unmodified, **Then** it still passes.

---

### User Story 3 - Automatic backend selection per OS (Priority: P3)

An application developer building a cross-platform app wants to write `zig build` (or `zig build
run`) without specifying `-Dbackend=...` and get the right native backend for the host OS
automatically, falling back sensibly when none is available.

**Why this priority**: This is explicitly gated in the existing roadmap on Win32 and Cocoa
existing (README: "`auto` backend resolving per-OS once win32/cocoa exist"), so it cannot start
before P1 and P2 land, and it is a convenience feature on top of already-working explicit
selection — an app can always work today by passing `-Dbackend=gtk4` etc.

**Independent Test**: On a Linux host, build without `-Dbackend`, confirm GTK4 is selected; on a
(simulated/CI) Windows target, confirm Win32 is selected; on macOS, confirm Cocoa is selected;
on an OS with none of the three available, confirm headless is selected with a clear build-time
message explaining why.

**Acceptance Scenarios**:

1. **Given** a build with no `-Dbackend` flag on Linux, **When** the build runs, **Then** the
   GTK4 backend is selected if the GTK4 runtime is detected, matching today's manual
   `-Dbackend=gtk4` behavior.
2. **Given** a build with no `-Dbackend` flag targeting Windows, **When** the build runs,
   **Then** the Win32 backend is selected.
3. **Given** a build with no `-Dbackend` flag targeting macOS, **When** the build runs, **Then**
   the Cocoa backend is selected.
4. **Given** a build with no `-Dbackend` flag on a host/target with no supported native backend
   detected, **When** the build runs, **Then** headless is selected and a clear message is
   emitted explaining that no native backend was found, rather than a silent surprise or a hard
   failure.
5. **Given** any of the above, **When** the developer instead passes an explicit `-Dbackend=...`,
   **Then** the explicit choice always overrides auto-detection.

### Edge Cases

- What happens on a Win32/Cocoa host that lacks the expected native libraries (rare, since both
  are OS-bundled, but relevant on e.g. minimal Windows Server SKUs)? (Falls back to headless with
  the same explanatory message as User Story 3's "none detected" case.)
- What happens to the GTK4-only styling assumptions from the widget-state-styling feature (e.g.
  disabled/invalid visual states) on Win32/Cocoa? (Each backend implements the same contract
  points using its own native equivalent — e.g. `EnableWindow(FALSE)` on Win32, `setEnabled:NO`
  on Cocoa — visual details differ, but the observable `.enabled`/`.valid` state and blocked-
  interaction behavior described in that feature must match.)
- What happens when cross-compiling (e.g. building the Win32 backend from a Linux host)? (Must be
  possible, since Zig supports cross-compilation and the existing GTK4 backend's build-time
  library detection already special-cases the local/host case — this feature must not assume the
  build host and the run target are the same OS.)

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The Win32 backend MUST implement the full backend contract (`init`, `deinit`,
  `run(windows)`, `quit`, and all widget `setX` operations) defined in `src/backend/backend.zig`.
- **FR-002**: The Cocoa backend MUST implement the same full backend contract as Win32.
- **FR-003**: Every existing widget type (`Label`, `Button`, `TextInput`, `Checkbox`, `Dropdown`,
  `Slider`, `Box`, `Form`) MUST have a working native peer on both Win32 and Cocoa, matching the
  behavior already specified for GTK4 in the README's widget table.
- **FR-004**: Both new backends MUST preserve the state/event convention (Constitution Principle
  III) exactly as GTK4 does today — `setX` never fires callbacks, `notifyX` does and drops
  equal-value updates.
- **FR-005**: Neither new backend's addition MUST change the behavior of the headless backend or
  cause any existing headless test to fail (Constitution Principle II).
- **FR-006**: Once both Win32 and Cocoa exist, the build MUST support an `auto` backend mode that
  selects a backend based on the build/run target's OS, without requiring `-Dbackend=...` to be
  passed explicitly.
- **FR-007**: `auto` mode MUST prefer, in order: the explicitly-requested backend if one is
  passed; otherwise the native backend matching the target OS if available; otherwise headless,
  with a clear message stating that no native backend was found for the target.
- **FR-008**: `auto` mode MUST work correctly for cross-compilation targets (the target OS, not
  the build host OS, determines the selected backend).

### Key Entities

- **Backend**: an implementation of the contract in `src/backend/backend.zig`; this feature adds
  two new concrete backends (Win32, Cocoa) and one new selection mode (`auto`) on top of the
  existing contract — it defines no new widget types or public API entities.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: `examples/form.zig` and `examples/counter.zig` run correctly, with every widget
  functioning, on Windows via the Win32 backend.
- **SC-002**: The same two examples run correctly on macOS via the Cocoa backend.
- **SC-003**: A cross-platform project can be built with a single `zig build` command (no
  `-Dbackend` flag) on Linux, Windows, and macOS hosts and get a working native window on each,
  verified once per OS.
- **SC-004**: `just check` (or its cross-platform equivalent) passes on all three OSes with no
  regression to headless or GTK4 behavior.

## Assumptions

- This feature is scoped to bringing Win32 and Cocoa to the same functional parity GTK4 already
  has for the widget set that exists at the time this spec was written; new widgets introduced by
  the form-widgets and widget-state-styling features are follow-up parity work, not blocking this
  feature's completion, per Constitution Principle IV (no half-finished backend is merged for the
  widgets it does cover, but covering every future widget on day one is not required to ship this
  wave).
- Packaging/distribution of native binaries (installers, code signing, etc.) is out of scope; this
  feature is about the backend implementations and build-time selection only.
- "Auto" backend selection is a build-time (comptime) decision consistent with the existing
  backend-selection mechanism (Constitution Principle V), not a runtime choice.
