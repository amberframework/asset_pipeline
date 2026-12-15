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
3. Tag only the commit whose macOS runs passed, as `v<version>`, push the tag,
   and publish the GitHub release `asset_pipeline <version>` with the commit
   hash, the tarball and its sha256.
