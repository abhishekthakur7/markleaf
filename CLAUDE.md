# Project instructions

## Architecture

- Take a bird's-eye view before going deeper. Any change that needs architectural judgment starts from how the whole application fits together, not from the specific point being changed. Solving only the local point adds unnecessary complexity.
- Keep the design maintainable, extensible, and abstracted at the right levels.
- Prefer deep modules: small, simple interfaces that hide substantial implementation.

## Build

- Minimum deployment target is macOS 26.
- Everything must build and test with command-line tools (`swift build`, `swift test`), not only Xcode.

## Code

- Do not add redundant code comments. Comment only what the code cannot say itself.

## Tests

- Validate behavior, not implementation.
- Parameterize similar tests instead of repeating them.
- Do not add redundant tests. Each test must cover something no other test does.
