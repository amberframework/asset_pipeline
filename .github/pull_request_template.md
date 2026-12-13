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
<!-- Give one row per input. Cite the standard and section or the code that sets the limit. Name the spec at `path:line` for each edge. Give one step below the minimum and one above the maximum, with the exact error class and message asserted. Include the result for missing input. Explain any unbounded edge. For changes without inputs, replace the table with “None” and explain why under Scope. -->

| Input | Valid range | Source of the limit | Smallest valid | Largest valid | One step outside each, and the exact error asserted |
|---|---|---|---|---|---|
| | | | | | |

## Why
<!-- The problem and its evidence (failing spec, measurement, report), readable without opening the issue. -->

## How to verify
**Before:** <!-- what happened on the parent commit -->
**After:** <!-- what happens now, and the command or spec that shows it -->

## Testing
<!-- Each new or changed spec and what it covers. Paste the command and its result line. -->

## Checklist
- [ ] When an issue applies, I reread it, its comments and linked pull requests just before opening this PR. Otherwise I explained the typo or broken link under Issue.
- [ ] The specs and `crystal-alpha tool format --check` pass on this pull request
- [ ] Dependency changes are pinned to an exact version and the lock file carries the checksum
- [ ] No debug output, secrets or unrelated files
- [ ] Results that ran only on my machine are labeled unverified
