# Asset Pipeline Release Checklist

Pull requests and default-branch pushes skip macOS until our own macOS test
VMs take over, so macOS runs on the exact commit that gets tagged.

1. Set `version:` in `shard.yml` and run `ruby scripts/version_references.rb write`.
   Commit the result on `release/X.Y.Z`, or merge the release pull request to
   `main` once CI is green.
2. Run the macOS workflows manually on that exact commit and wait for every
   macOS job to pass:
   `gh workflow run core.yml -R amberframework/asset_pipeline --ref <release branch or commit's branch>`,
   `gh workflow run initiative-cross-platform-ui.yml -R amberframework/asset_pipeline --ref <release branch or commit's branch>`
   and `gh workflow run tap-latency-macos.yml -R amberframework/asset_pipeline --ref <release branch or commit's branch>`
   (or Actions > Core library, Cross-platform UI initiative CI, and Tap latency
   (macOS) > Run workflow). A manual run tests the branch head, so list each
   file's manual run on the full SHA you will tag
   (`gh run list -R amberframework/asset_pipeline --workflow <file> -e workflow_dispatch -c <full sha>`)
   and confirm it passed. If the commit changes, run them again.
3. Check the install set immediately before tagging. The push to `release/**`
   starts a check with the newest published companions. For a manual check,
   use the pushed release branch at the commit you plan to tag. Choose one
   of the two dispatch commands below.

   The check reads this release's own section of `CHANGELOG.md`, headed
   `## <version> (<date>)`, and stops when it is missing.

   For a coordinated release, set `follows` to one or two space-separated
   `LIB=VERSION@SHA` entries for `grant` or `amber`. Use a newer version
   without the leading `v` and a full lowercase commit SHA for each. Include
   a separate `Released next: LIB VERSION` line for each in the release's
   section of `CHANGELOG.md` before pushing the release commit.
   The run always tries the companions you name, also when the published ones
   already work, and stops when a commit carries another version than the one
   you named.

   ```bash
   branch=$(git branch --show-current)
   sha=$(git rev-parse HEAD)

   # Published companions
   gh workflow run install-set.yml -R amberframework/asset_pipeline --ref "$branch"

   # Coordinated release
   gh workflow run install-set.yml -R amberframework/asset_pipeline --ref "$branch" \
     -f "follows=${follows:?Set follows to the planned companion pins}"

   # Check the run for the full commit SHA
   gh run list -R amberframework/asset_pipeline --workflow install-set.yml \
     --commit "$sha" --json headSha,event,conclusion,url
   ```

   Only a green **Installs beside the newest releases** run on the exact
   commit admits the tag. Match `headSha` to `$sha` and confirm the run
   concluded with `success`. Paste the report from the job summary into
   the release page.
4. Tag only the commit whose macOS runs passed, as `v<version>`, push the tag,
   and publish the GitHub release `asset_pipeline <version>` with the commit
   hash, the tarball and its sha256.

## Cross-platform UI results

Hosted macOS 26 jobs run on manual dispatches, release branch pushes and tags.
Check the run's full SHA and each job before tagging. The macOS gate aggregates
the hosted jobs. Check Linux lint and Linux web separately.

- Expect convention lint to report zero diagnostics. Check the Linux and macOS
  web suites and the native macOS suite for positive example counts, zero
  failures and zero errors. Record pending counts separately.
- Expect `Swift package tests (macOS)` to report every test of
  AssetPipelineSwiftKit with zero failures. Record skipped tests separately.
- Android and iOS native spec jobs are placeholders with zero examples.
  The iOS simulator build and visual audit are separate, required jobs.
- Confirm that the web pages, macOS executable and iOS simulator app built
  and that each audit used its matching artifact. Check all five light screens
  on desktop web, macOS and iPhone 17 against their committed visual baselines.
  The web audit also runs axe-core on each screen. Inspect the audit artifacts
  for captures and diffs when a comparison fails.
- A skipped build or audit is incomplete. Resolve failures before tagging and
  repeat all three workflows on any replacement SHA.
