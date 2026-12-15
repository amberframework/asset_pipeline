# Asset Pipeline Release Checklist

1. Run the macOS workflows manually on the release commit and wait for every
   macOS job to pass before tagging:
   `gh workflow run core.yml -R amberframework/asset_pipeline --ref <release branch or commit's branch>`,
   `gh workflow run initiative-cross-platform-ui.yml -R amberframework/asset_pipeline --ref <release branch or commit's branch>`
   and `gh workflow run tap-latency-macos.yml -R amberframework/asset_pipeline --ref <release branch or commit's branch>`
   (or Actions > Core library, Cross-platform UI initiative CI, and Tap latency
   (macOS) > Run workflow). Pull requests and default-branch pushes skip macOS
   until our own macOS test VMs take over.
2. Set `version:` in `shard.yml`, run `ruby scripts/version_references.rb write`,
   and merge the release pull request once CI is green.
3. Tag the release commit `v<version>`, push the tag, and publish the GitHub
   release `asset_pipeline <version>` with the commit hash, the tarball and its
   sha256.
