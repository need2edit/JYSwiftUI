# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

JYSwiftUI is a Swift Package library providing reusable SwiftUI components/utilities. It is a library (not an app), distributed via Swift Package Manager.

## Build & Test Commands

```bash
# Build
swift build

# Run all tests
swift test

# Run a single test
swift test --filter JYSwiftUITests/testName
```

## Architecture

- **Swift 6** language mode with swift-tools-version 6.3
- **Swift Testing** framework (uses `@Test` macro, `#expect`, async/throws)
- Single module: `JYSwiftUI` (library product)
- No external dependencies
- Source: `Sources/JYSwiftUI/`
- Tests: `Tests/JYSwiftUITests/`
