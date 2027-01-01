
## If a secret leaks

Revoke it first. Deleting the file does not remove it from Git history.

## Commit messages

They follow Conventional Commits, because the release job reads them to choose the next version:

| You write | Version change |
|---|---|
| `fix: ...`, `perf: ...` | patch, 1.2.3 to 1.2.4 |
| `feat: ...` | minor, 1.2.3 to 1.3.0 |
| `feat!: ...`, or a `BREAKING CHANGE:` line in the body | major, 1.2.3 to 2.0.0 |
| `docs`, `test`, `ci`, `chore`, `build`, `refactor`, `style` | no release |

Run this once after cloning, and a badly formatted message is refused on your machine:

```bash
pip install pre-commit && pre-commit install
```

CI checks the same rules again, because a local hook can be skipped.
