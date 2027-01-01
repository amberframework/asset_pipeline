# Design (a) of STUDY.md, for measuring: a hosted button reports the width of
# its own content whatever width it had last, and the row has no measuring step.
system("git", "apply", "proof-304/design-a.patch") or abort "the patch does not fit"
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/HostingHelpers.swift"
text = File.read(path)
mode = '"AP_MODE"] ?? "1") ?? 1'
abort "no single mode line" unless text.scan(mode).size == 1
File.write(path, text.sub(mode, '"AP_MODE"] ?? "2") ?? 2'))
