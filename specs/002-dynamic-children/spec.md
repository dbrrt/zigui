# Feature Specification: Dynamic Children

**Feature Branch**: `002-dynamic-children`

**Created**: 2026-09-20

**Status**: Draft

**Input**: User description: "Dynamic children (append/remove after run) (README roadmap)"

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Append a widget to a running window (Priority: P1)

An application developer wants to add a new row to a list (e.g. a new item in a to-do list, a new
row in a dynamic form) while the window is already open and running, without rebuilding the whole
tree.

**Why this priority**: This is the core capability the feature exists for; without append, remove
has nothing meaningful to remove that wasn't there from the start, and no other roadmap item
depends on it, so it can ship as a standalone MVP.

**Independent Test**: Realize a window with an empty `Box`, call `box.append(...)` to add a
`Label` after `app.run()` has started (under headless, immediately after realization since there
is no real event loop), and assert the new child is present in the tree and, on GTK4, visible in
the running window.

**Acceptance Scenarios**:

1. **Given** a realized `Box` with 2 children, **When** the developer calls
   `box.append(win.label(...))`, **Then** the box has 3 children in order, and the third is the
   newly appended widget.
2. **Given** a realized `Box` on the GTK4 backend, **When** a child is appended, **Then** the
   native container shows the new child without requiring the window to be recreated or
   re-shown.
3. **Given** a realized `Form` (two-column grid) with N rows, **When** the developer appends a
   new caption/field pair, **Then** it appears as row N+1, aligned with existing rows.

---

### User Story 2 - Remove a widget from a running window (Priority: P2)

An application developer wants to remove a widget that is no longer relevant (e.g. deleting a
to-do item, removing a validation message) while the window is open.

**Why this priority**: Depends on the same container plumbing as append and is naturally
sequenced second, but is independently valuable and testable — an app can ship append-only lists
(P1) before remove is needed.

**Independent Test**: Realize a `Box` with 3 children, call `box.remove(child)` for the middle
one, assert the box has 2 children left in the original relative order, and that the removed
widget is no longer reachable from the tree.

**Acceptance Scenarios**:

1. **Given** a realized `Box` with children `[A, B, C]`, **When** the developer calls
   `box.remove(B)`, **Then** the box has children `[A, C]`.
2. **Given** a realized `Box` on the GTK4 backend, **When** a child is removed, **Then** the
   native container no longer displays it, and remaining children keep their relative layout.
3. **Given** a widget that has already been removed, **When** `remove` is called on it again,
   **Then** the call is a documented no-op (or a clear programmer error, per Assumptions) rather
   than a crash.

### Edge Cases

- What happens when `append` is called before the window has been realized (before `app.run()`)?
  (Must behave the same as adding a child during initial tree construction today — no special
  "already running" requirement.)
- What happens when the last remaining child of a container is removed? (Container becomes empty
  and continues to render/behave like any other empty container.)
- What happens when a widget still referenced elsewhere by the developer (e.g. stored in their own
  struct) is removed from its container? (The widget instance itself remains valid to read until
  the arena that owns it is torn down; only its presence in the container's child list and native
  parent-child relationship changes.)
- What happens on `Form`, whose rows are two widgets (caption + field) rather than one — does
  `remove` take the row as a unit? (Yes: removing a `Form` row removes both cells together to
  avoid leaving a caption without its field or vice versa.)

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: `Box` MUST expose an `append` operation that adds a widget as its new last child,
  usable both before and after the window has been realized.
- **FR-002**: `Box` MUST expose a `remove` operation that removes a specific existing child,
  preserving the relative order of the remaining children.
- **FR-003**: `Form` MUST expose row-level `append`/`remove` operations that add or remove a
  caption/field pair as a unit, keeping the two-column alignment invariant intact for all
  remaining rows.
- **FR-004**: When a container is realized (has a native peer), `append`/`remove` MUST propagate
  the change to the native peer immediately, without requiring the window to be re-shown or
  recreated.
- **FR-005**: When a container has not yet been realized, `append`/`remove` MUST update the
  in-memory tree only; the change is picked up the same way any other initial child is when the
  tree is later realized.
- **FR-006**: `append`/`remove` MUST work fully under the headless backend, including via test
  helpers that inspect a container's current child list after a mutation.
- **FR-007**: Removing a widget MUST NOT deallocate it; widget memory continues to be owned by the
  `App` arena for the lifetime of the app, consistent with existing allocation behavior — `remove`
  only changes tree/parent-child membership.
- **FR-008**: Calling `remove` with a widget that is not currently a child of the container MUST
  be handled in a defined, non-crashing way (see Assumptions for the chosen behavior).

### Key Entities

- **Container**: any widget type that holds children (`Box`, `Form`); this feature adds mutation
  operations to that shared concept rather than introducing a new widget type.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A developer can add or remove an item from a running window with a single method
  call, with the change visible immediately without restarting the app.
- **SC-002**: Headless tests cover append/remove on both `Box` and `Form`, both before and after
  realization, and both pass under `zig build test`.
- **SC-003**: A demo (extending `examples/counter.zig` or a new example) shows a dynamic list
  where items can be added and removed while the window is running, verified once visually on the
  GTK4 backend.
- **SC-004**: `just check` continues to pass with no regression to existing container behavior.

## Assumptions

- Calling `remove` with a widget that is not a child of the given container is treated as a
  programmer error surfaced via Zig's standard error/assert mechanisms, not a silent no-op —
  consistent with the toolkit's existing preference for explicit failure over silently ignoring
  misuse.
- Reordering existing children (moving a child to a different position without removing it) is
  out of scope for this feature; only append-at-end and remove-anywhere are covered.
- `Dropdown` option lists, which are not "children" in the widget-tree sense, are out of scope
  here even though they are also currently fixed at construction time.
