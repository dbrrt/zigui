# zigui — common development tasks.
# Override the backend on any recipe: `just backend=gtk4 demo`

backend := "headless"

# List available recipes
default:
    @just --list

# Build the library and all examples
build:
    zig build -Dbackend={{ backend }}

# Run the unit tests (headless backend)
test:
    zig build test

# Run the form demo
demo:
    zig build run-form -Dbackend={{ backend }}

# Run the form demo in a real GTK4 window
demo-gtk:
    @just backend=gtk4 demo

# Run the counter demo
counter:
    zig build run-counter -Dbackend={{ backend }}

# Run the minimal hello example
hello:
    zig build run-hello -Dbackend={{ backend }}

# Format all Zig sources in place
fmt:
    zig fmt build.zig build.zig.zon src examples tests tools

# Verify formatting without rewriting files
fmt-check:
    zig fmt --check build.zig build.zig.zon src examples tests tools

# Run the widget gallery
gallery:
    zig build run-gallery -Dbackend={{ backend }}

# Capture native Cocoa screenshots of every component into docs/screenshots/
screenshots:
    zig build screenshots -Dbackend=cocoa

# Validate and check links/accessibility of the OpenMint documentation site
docs-check:
    omint validate docs
    omint broken-links docs --check-anchors
    omint a11y docs

# Preview the OpenMint documentation site locally
docs-dev:
    omint dev docs

# Build with every backend that links on this machine
build-all:
    zig build -Dbackend=headless
    @echo "gtk4/win32/cocoa need their platform SDKs; skipping"

# Everything CI should run
check: fmt-check test build

# Remove build outputs and the local cache
clean:
    rm -rf zig-out .zig-cache
