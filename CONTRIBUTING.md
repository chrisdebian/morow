# Contributing to MOROW

MOROW is in early development and not yet ready for general contributions.
This document will grow as the project matures.

## Before You Start

- Read the [README](README.md) for an overview of the project
- Read [ARCHITECTURE.md](ARCHITECTURE.md) for settled design decisions
- Check [roadmap_and_todo_list.md](roadmap_and_todo_list.md) for current priorities

## Suggesting ideas

Before opening a feature request, check:

1. **[What MOROW is not](README.md#what-morow-is-not)** — if your idea falls outside MOROW's scope, it is unlikely to be accepted regardless of quality.
2. **[roadmap_and_todo_list.md](roadmap_and_todo_list.md)** — your idea may already be planned or in the parking lot.

If your idea fits, open an Issue using the Feature Request template and describe what problem you are trying to solve. Implementation suggestions are welcome but optional — the *why* matters more than the *how* at this stage.

## Language

British English throughout — in all code comments, documentation, commit
messages, and user-visible strings.

## Building

```bash
dart format --set-exit-if-changed .
flutter analyze --fatal-infos
flutter test
flutter build apk --debug
```

All four must pass before opening a pull request.

## Tests

- All new logic must have corresponding unit tests
- Coverage threshold: 80% (enforced via `very_good_coverage`)

```bash
flutter test --coverage
dart pub global activate very_good_coverage
very_good_coverage --min-coverage 80
```

## Commit Style

Follow [Conventional Commits](https://www.conventionalcommits.org/):
`feat:`, `fix:`, `docs:`, `chore:`, `refactor:`. Subject lines under 72
characters. Body explains *why*, not *what*.

## Dependencies

Open source dependencies always preferred. Proprietary dependencies are only
acceptable where no viable open source alternative exists — discuss in an
issue before adding one.

## iOS Contributions

MOROW is built with Flutter. The business logic, UI, maps, GPS recording,
and gamification all compile to both Android and iOS from a single codebase.
An iOS contributor with Apple hardware and an Apple Developer account can add
iOS support — certificates, signing, permission strings, platform-specific
testing — without rewriting anything. See ARCHITECTURE.md for details.

## Licence

By contributing to MOROW you agree that your contributions will be licenced
under the [GNU General Public License v3.0](LICENCE).
