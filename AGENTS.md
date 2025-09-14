# Repository Guidelines

## Project Structure & Module Organization
- Source: `MyApp01/` (e.g., `AppDelegate.swift`, feature folders under `Features/`).
- Tests: `MyApp01Tests/` (unit) and `MyApp01UITests/` (UI/integration).
- Assets: `MyApp01/Resources/` (e.g., `Assets.xcassets`, `Localizable.strings`).
- Project files: `MyApp01.xcodeproj` or `MyApp01.xcworkspace` (if using packages/pods).

## Build, Test, and Development Commands
- Open in Xcode: `xed .` or `open MyApp01.xcodeproj`.
- List schemes: `xcodebuild -list -project MyApp01.xcodeproj`.
- Build (Debug): `xcodebuild -scheme MyApp01 -configuration Debug build`.
- Run tests: `xcodebuild test -scheme MyApp01 -destination 'platform=iOS Simulator,name=iPhone 15'`.
- Resolve packages (SPM): `xcodebuild -resolvePackageDependencies`.

## Coding Style & Naming Conventions
- Indentation: 2 spaces; max line length ~120.
- Types: PascalCase (e.g., `LoginViewModel`); methods/vars: lowerCamelCase.
- One primary type per file; filename matches the type.
- Prefer value types; mark `final` or `private` where appropriate.
- Lint/format (if configured): run `swiftformat .` and `swiftlint` before committing.

## Testing Guidelines
- Framework: XCTest for unit and UI tests.
- Naming: `test_<behavior>_<condition>()` (e.g., `testLogin_failsWithEmptyPassword`).
- Coverage: target ≥80% for new/changed code; test public API and critical paths.
- Run: Xcode `Product > Test` or `xcodebuild test` as above.

## Commit & Pull Request Guidelines
- Commits: short, imperative subject; meaningful body when needed.
- Suggested types: `feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `chore:`.
- PRs: include description, linked issues, steps to verify, and screenshots for UI changes; call out migrations/breaking changes.

## Security & Configuration Tips
- Do not commit secrets or API keys. Use `.xcconfig` for local settings and add to `.gitignore`.
- Keep environment-specific values in config, not in code.

