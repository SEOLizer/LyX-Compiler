# Contributing to Lyx

Read the [license](LICENSE) before you contribute. Lyx is not open source.

## Branches and pull requests

- Create your branch from `develop`.
- Open the pull request against `develop`. Do not push to `main`.
- GitHub closes `Closes #N` only on merge into `main`.
  After a merge into `develop`, close the issue by hand.

## Build and test

| Command | Purpose |
|---------|---------|
| `make build` | Build the compiler |
| `make test-schnell FILTER=<area>` | Run a subset of the tests while you work |
| `make test` | Run the full test suite |
| `make test-lyx` | Run the Lyx test suite |
| `make singularity` | Check the self-hosting fixed point |

Run `make test` and `make test-lyx` before you open a pull request.

Add each new test to `tests/liste-parallel.txt`.
Use `tests/liste-seriell.txt` for timing tests, self-builds and fixed ports.

## Code

- Implement changes completely. Do not add stubs.
- Catch-all and default cases must fail with an error message.
- Grammar changes must also update [docs/ebnf.md](docs/ebnf.md).

The detailed working rules (German) are in [CLAUDE.md](CLAUDE.md).
