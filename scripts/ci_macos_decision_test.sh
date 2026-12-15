#!/usr/bin/env bash
# Tests scripts/ci_macos_decision.sh against fixture histories.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/ci_macos_decision.sh"
root="$(cd "$(dirname "$0")/.." && pwd)"
repo="$(cd "$(dirname "$0")/.." && pwd)"

# The cases run against the MACOS_PATHS list in core.yml, so the list the
# workflow uses is the list under test. Both workflows keep the same list.
macos_paths_of() {
  awk '/^ *MACOS_PATHS: \|$/ { found = 1; match($0, /^ */); key = RLENGTH; next }
       found { match($0, /^ */); if (RLENGTH <= key) exit; sub(/^ +/, ""); print }' "$1"
}
core_paths="$(macos_paths_of "$repo/.github/workflows/core.yml")"
initiative_paths="$(macos_paths_of "$repo/.github/workflows/initiative-cross-platform-ui.yml")"
[ -n "$core_paths" ] || { echo "FAIL no MACOS_PATHS block in core.yml"; exit 1; }
[ "$core_paths" = "$initiative_paths" ] || {
  echo "FAIL MACOS_PATHS differs between core.yml and initiative-cross-platform-ui.yml"; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
git init -q
git config user.name AgentC
git config user.email agent_c@agentc.consulting
mkdir -p src/app spec docs .github/workflows ext
printf 'module App\n  def self.run; end\nend\n' > src/app/plain.cr
printf 'module App\n  {%% if flag?(:darwin) %%}\n  X = 1\n  {%% end %%}\nend\n' > src/app/darwin_only.cr
printf 'describe App do\nend\n' > spec/app_spec.cr
printf '# Docs\n' > docs/guide.md
printf 'name: CI\n' > .github/workflows/ci.yml
git add -A && git commit -qm base
base="$(git rev-parse HEAD)"

export MACOS_PATHS="$core_paths"
failures=0
check() { # name expected [env assignments...] -- with HEAD_SHA set by caller
  local name="$1" expected="$2"; shift 2
  local actual
  actual="$(env "$@" bash "$script")"
  if [ "$actual" = "$expected" ]; then echo "ok   $name -> $actual"
  else echo "FAIL $name: expected $expected, got $actual"; failures=$((failures + 1)); fi
}
pr() { # name expected head_sha [extra env]
  local name="$1" expected="$2" head="$3"; shift 3
  check "$name" "$expected" EVENT_NAME=pull_request BASE_REPO=o/r HEAD_REPO=o/r BASE_SHA="$base" HEAD_SHA="$head" "$@"
}
branch() { git checkout -q -B "$1" "$base"; }
commit() { git add -A && git commit -qm "$1" && git rev-parse HEAD; }

branch spec-only;  printf 'it "x" { }\n' >> spec/app_spec.cr; h="$(commit spec)";      pr "spec-only change" skip "$h"
branch docs-only;  printf 'more\n' >> docs/guide.md;           h="$(commit docs)";      pr "docs-only change" skip "$h"
branch plain-src;  printf '# note\n' >> src/app/plain.cr;      h="$(commit plain)";     pr "source without platform code" skip "$h"
branch flag-file;  printf '# note\n' >> src/app/darwin_only.cr; h="$(commit flag)";     pr "file with flag?(:darwin)" run "$h"
branch flag-added; printf '{%% if flag?(:unix) %%}{%% end %%}\n' >> src/app/plain.cr; h="$(commit add)"; pr "flag?(:unix) added" run "$h"
branch arm64-added; printf '{%% if flag?(:arm64) %%}{%% end %%}\n' >> src/app/plain.cr; h="$(commit arm64)"; pr "flag?(:arm64) added" run "$h"
branch flag-gone;  git rm -q src/app/darwin_only.cr;           h="$(commit gone)";      pr "platform file deleted" run "$h"
branch lib-added;  printf 'lib LibFoo\n  fun foo : Int32\nend\n' > src/app/binding.cr; h="$(commit lib)"; pr "lib binding added" run "$h"
branch link-added; printf '@[Link("z")]\n' > src/app/linked.cr; h="$(commit link)";    pr "@[Link] added" run "$h"
branch c-source;   printf 'int x;\n' > ext/shim.c;               h="$(commit c)";         pr "C source" run "$h"
branch workflow;   printf '# x\n' >> .github/workflows/ci.yml;  h="$(commit wf)";        pr "workflow change" run "$h"
branch manifest;   printf 'name: app\n' > shard.yml;            h="$(commit shard)";     pr "shard.yml change" run "$h"
branch ios-flag;   printf '{%% if flag?(:ios) %%}{%% end %%}\n' >> src/app/plain.cr; h="$(commit ios)"; pr "flag?(:ios) added" run "$h"
branch release-flag; printf '{%% if flag?(:release) %%}{%% end %%}\n' >> src/app/plain.cr; h="$(commit rel)"; pr "non-platform flag" skip "$h"
# asset_pipeline paths: Apple native code, its specs, samples and audit inputs.
path_case() { # name expected path
  branch "case-$((++case_number))"; mkdir -p "$(dirname "$3")"; printf 'x = 1\n' >> "$3"
  pr "$1" "$2" "$(commit "$1")"
}
case_number=0
path_case "Swift package source" run swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/View.txt
path_case "Package.swift" run swift/AssetPipelineSwiftKit/Package.swift
path_case "Package.resolved elsewhere" run samples/other/Package.resolved
path_case "Xcode project" run samples/other/App.xcodeproj/project.pbxproj
path_case "asset catalog" run samples/other/Assets.xcassets/Contents.json
path_case "Info.plist" run samples/other/Info.plist
path_case "xcodegen project.yml" run samples/other/project.yml
path_case "root Makefile" run Makefile
path_case "linkage check the macOS web job runs" run scripts/check_default_require_linkage.rb
path_case "other Ruby script" skip scripts/check_default_require_linkage_notes.md
path_case "src/ui.cr" run src/ui.cr
path_case "shared UI file" run src/ui/state.cr
path_case "shared view" run src/ui/views/button.cr
path_case "native bridge Crystal" run src/ui/native/objc_handle.cr
path_case "AppKit renderer" run src/ui/renderers/appkit_renderer.cr
path_case "AppKit renderer part" run src/ui/renderers/appkit/surfaces.cr
path_case "UIKit renderer" run src/ui/renderers/uikit/surfaces.cr
path_case "Android renderer" run src/ui/renderers/android_renderer.cr
path_case "native app entry" run src/asset_pipeline/native_app.cr
path_case "macOS native spec" run spec/native_macos/app_host_spec.cr
path_case "iOS native spec" run spec/native_ios/README.md
path_case "UI spec used by the audit" run spec/ui/hig_validation/form_spec.cr
path_case "native sample" run samples/cross_platform/hig_bridge.cr
path_case "demo sample" run samples/initiative-cross-platform-ui-demo/app.cr
path_case "voyager sample" run samples/initiative-cross-platform-ui-voyager/app.cr
path_case "Trail Pack sample" run samples/open_vs_premium/README.md
path_case "native spike sample" run samples/phase-08b-native-spike/Makefile
path_case "audit harness" run scripts/audit_harness.cr
path_case "CDP probe" run scripts/cdp_probes/axe_probe.cr
path_case "native bridge build" run scripts/build_native_bridge.rb
path_case "objc_msgSend check" run scripts/check_objc_msgsend_bindings.cr
path_case "iOS build script" run scripts/build_ios.sh
path_case "visual diff" run scripts/visual_diff.cr
path_case "vendored audit engines" run vendor/audit/axe.min.js
path_case "visual baselines" run docs/initiative-cross-platform-ui/baselines/macos/x.tolerance.json
path_case "spike" run spikes/notes.txt
path_case "web renderer part" skip src/ui/renderers/web/surfaces.cr
path_case "web renderer" skip src/ui/renderers/web_renderer.cr
path_case "web fallback script" skip src/ui/web/action_sheet_fallback.js
path_case "web spec" skip spec/web/ui/button_spec.cr
path_case "web component" skip src/components/elements/button.cr
path_case "asset pipeline core" skip src/asset_pipeline/front_loader.cr
path_case "Amber web spike" skip samples/phase-08-amber-spike/app.cr
path_case "initiative docs" skip docs/initiative-cross-platform-ui/handoff/notes.md
path_case "README" skip README.md

branch spec-only2; printf 'it "y" { }\n' >> spec/app_spec.cr; h="$(commit spec2)"

pr "fork pull request" run "$h" HEAD_REPO=someone/r
pr "missing base repo" run "$h" BASE_REPO=
pr "malformed head sha" run "${h:0:39}"
pr "unknown head sha" run "$(printf 'f%.0s' {1..40})"
pr "empty path list" run "$h" MACOS_PATHS=
pr "no changes" run "$base"
check "workflow_dispatch" run EVENT_NAME=workflow_dispatch
check "push to tag" run EVENT_NAME=push REF=refs/tags/v2.0.0
check "push to release branch" run EVENT_NAME=push REF=refs/heads/release/2.0
check "push to default branch" skip EVENT_NAME=push REF=refs/heads/main
check "unknown event" run EVENT_NAME=merge_group
check "no event" run EVENT_NAME=
check "push with no REF" run EVENT_NAME=push REF=
check "push with a ref outside refs/" run EVENT_NAME=push REF=main
# A file larger than a pipe buffer with its platform code near the top, so
# a reader that stops at the first match leaves most of the file unread.
branch large-file; { printf '{%% if flag?(:darwin) %%}{%% end %%}\n'; for i in $(seq 1 4000); do printf '# filler line %05d of a large source file\n' "$i"; done; } > src/app/large.cr; git add -A; git commit -qm large-base; large_base="$(git rev-parse HEAD)"; printf '# note\n' >> src/app/large.cr; h="$(commit large)"
check "large file (over 64 KB) with flag?(:darwin) near the top" run EVENT_NAME=pull_request BASE_REPO=o/r HEAD_REPO=o/r BASE_SHA="$large_base" HEAD_SHA="$h"
branch libc-call; printf 'module App\n  PID = LibC.getpid\nend\n' > src/app/plain.cr; h="$(commit libc)"; pr "LibC call added" run "$h"
branch fun-added; printf 'fun app_callback(value : Int32) : Int32\n  value\nend\n' > src/app/callback.cr; h="$(commit fun)"; pr "top-level fun added" run "$h"

# A changed file whose blob cannot be read runs macOS: a partial clone
# (as CI checks out with filter: blob:none) whose remote is gone.
branch unreadable; printf '# note\n' >> src/app/plain.cr; h="$(commit unreadable)"
pr "plain change, blob readable" skip "$h"
remote="$(mktemp -d)"
git clone -q --bare "$work" "$remote/origin.git"
git -C "$remote/origin.git" config uploadpack.allowFilter true
git clone -q --filter=blob:none --no-checkout "file://$remote/origin.git" "$remote/partial"
rm -rf "$remote/origin.git"
cd "$remote/partial"
pr "plain change, blob unreadable" run "$h"
cd "$work"
rm -rf "$remote"

ruby "$root/scripts/ci_macos_workflow_check.rb" check "$root/.github/workflows/core.yml" "$root/.github/workflows/initiative-cross-platform-ui.yml" || failures=$((failures + 1))

[ "$failures" -eq 0 ] || { echo "$failures failing case(s)"; exit 1; }
echo "all cases pass"
