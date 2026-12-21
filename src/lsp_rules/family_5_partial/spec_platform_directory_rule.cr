# Phase 10C.0 — Family 5 (partial): spec platform-directory convention.
#
# Enforces architecture-decisions.md Decision 5. Each spec belongs to a
# platform suite. The capture suite links the sample host separately from
# the main AppKit suite. Only the shared spec helper lives at the root.
#
# Phase 10C.0 iter 2: this rule now extends Phase 10A.0a's `ConventionRule`
# base class (per architect brief §4 line 133). Auto-discovery via
# `ConventionRule.inherited`. The runner (`scripts/lint_conventions.cr`)
# loads this file at compile time, instantiates the class, and applies
# `check(file_path, content)` to every discovered file.
#
# Test fixtures live under spec/web/lint_conventions/fixtures/ and any
# `*/fixtures/` path is excluded by the runner's `discover_files` walk
# (line 93 of scripts/lint_conventions.cr).

require "../convention_rule"

# Checks the platform directory of each spec.
class SpecPlatformDirectoryRule < ConventionRule
  RULE_NAME = "family_5_partial/spec_platform_directory"

  ALLOWED_DIRS = [
    "spec/web/",
    "spec/native_macos/",
    "spec/native_macos_capture/",
    "spec/native_ios/",
    "spec/native_android/",
  ]

  ALLOWED_ROOT_FILES = [
    "spec/spec_helper.cr",
  ]

  # The API card and browser latency runners compile these programs directly.
  # Keep their entry points stable without admitting specs or nested directories.
  private def standalone_probe?(path : String) : Bool
    return false if path.ends_with?("_spec.cr")
    return true if path == "spec/api_card_probes/probe_support.cr"
    return true if path == "spec/web_latency/web_frame_gate.cr"
    path.matches?(%r{\Aspec/api_card_probes/note_[a-z0-9_]+\.cr\z}) ||
      path.matches?(%r{\Aspec/web_latency/[a-z0-9_]+_probe\.cr\z})
  end

  def rule_name : String
    RULE_NAME
  end

  # `content` is provided by the runner for parity with other rules
  # (Family 1 reads content). This rule is path-based only, so content
  # is ignored.
  def check(file_path : String, content : String) : Array(Diagnostic)
    return [] of Diagnostic unless file_path.starts_with?("spec/")
    return [] of Diagnostic unless file_path.ends_with?(".cr")
    return [] of Diagnostic if standalone_probe?(file_path)
    return [] of Diagnostic if ALLOWED_ROOT_FILES.includes?(file_path)
    return [] of Diagnostic if ALLOWED_DIRS.any? { |directory| file_path.starts_with?(directory) }

    [
      Diagnostic.new(
        file_path: file_path,
        line: 1,
        rule_name: rule_name,
        message: "Spec file '#{file_path}' lives outside the platform-aware " \
                 "tree. Every spec must be in spec/web/, spec/native_macos/, " \
                 "spec/native_macos_capture/, spec/native_ios/, or spec/native_android/.",
        suggested_fix: "move to the directory of its deepest platform " \
                       "dependency: spec/native_<platform>/ when its " \
                       "assertions need that platform's flag, spec/web/ when " \
                       "it passes under plain `crystal spec`"
      ),
    ]
  end
end
