<!-- Keep each heading. Link the issue with Closes #N or Part of #N. For a typo or broken link, explain the correction after No issue: -->

## Issue
Closes #<!-- number -->

## What
<!-- One to three sentences naming what this changes. -->

## Scope
<!-- State what behavior changes and where. -->

## Files in reading order
<!-- List each changed path and its purpose. -->

## Boundaries
| Input | Accepted edge | One step outside | Missing input | Expected result |
|---|---|---|---|---|

## Why
<!-- The problem and its evidence (failing spec, measurement, report), readable without opening the issue. -->

## How to verify
**Before:** <!-- what happened on the parent commit -->
**After:** <!-- what happens now, and the command or spec that shows it -->

## Testing
<!-- Each new or changed spec and what it covers. Paste the command and its result line. -->

## Checklist
- [ ] I read the issue, its comments and linked pull requests again just before opening this
- [ ] The specs and `crystal-alpha tool format --check` pass on this pull request
- [ ] Dependency changes are pinned to an exact version and the lock file carries the checksum
- [ ] No debug output, secrets or unrelated files
- [ ] Results that ran only on my machine are labeled unverified
