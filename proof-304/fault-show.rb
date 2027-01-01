# Planted fault: the hosted views are measured before they show their changes.
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/HostingHelpers.swift"
text = File.read(path)
step = "    HostingHelpers.showChanges(of: listOfViews)\n"
abort "no single showing step" unless text.scan(step).size == 1
File.write(path, text.sub(step, ""))
