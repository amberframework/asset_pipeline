# Planted fault: the hosted views show their changes and are not measured at full width.
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/HostingHelpers.swift"
text = File.read(path)
step = "    HostingHelpers.measureAtFullWidth(listOfViews)\n"
abort "no single measuring step" unless text.scan(step).size == 1
File.write(path, text.sub(step, ""))
