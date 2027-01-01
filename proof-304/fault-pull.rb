# Planted fault: the product source of f51ae9a3, where a row inside a natural row pulls itself to its content with 951.
list_of_paths = %w[
  src/ui/layout/natural_width_row.cr
  src/ui/native/swiftkit_bridge.cr
  src/ui/renderers/uikit_renderer.cr
  swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/HostingHelpers.swift
]
system("git", "checkout", "f51ae9a3317dbab9811e756cbcbf5e1960825ed2", "--", *list_of_paths) || abort("the older source is not in this clone")
system("git", "reset", "-q")
