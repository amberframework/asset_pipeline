# Contributing to Asset Pipeline

Thank you for helping. Asset Pipeline builds web assets and a native UI for Crystal apps. Everyone, person or agent, follows the same steps. Follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## How a change starts

Follow [Amber’s contributor process](https://github.com/amberframework/amber/blob/v2-dev/.github/CONTRIBUTING.md). The shared workflow for issue claims and pull request checks is coming. Until it arrives, maintainers confirm assignments and review issue links manually.

1. Find or open an issue. Read the comments and linked pull requests. Ask to take the work and wait for a maintainer to confirm on the issue.
2. Use a coding assistant to investigate the change and run the checks. Review the diff and results yourself before submitting.
3. Check the issue again for overlapping work. Open a pull request against `main`. Under the Issue heading, use `Closes #N` for a complete fix or `Part of #N` for a partial change.
4. If you stop, leave a comment so a maintainer can free the issue for someone else.

For a typo or broken link, write `No issue:` and explain the correction.

## Run the checks before you push

```sh
minecart install --frozen
make test-web
/usr/bin/ruby scripts/version_references.rb check
```

## House style

- Crystal follows the official conventions, and `shard.yml` stays a package manifest.
- Every new dependency is pinned to an exact version and checked by hash.
- Write American English in code, comments, docs and commit messages.
- Describe what changed and how you checked it: paste the command and its result line.

## Security

Report a vulnerability privately as [SECURITY.md](../SECURITY.md) describes, never in a public issue.
