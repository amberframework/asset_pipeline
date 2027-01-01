# Planted fault: the row's steps touch every view that is not a stack, and look no deeper.
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/HostingHelpers.swift"
text = File.read(path)
hosted = "objc_getAssociatedObject(child, &kHostingControllerKey) == nil ? listOfHostedViews(below: child) : [child]"
abort "no single line that names a hosted view" unless text.scan(hosted).size == 1
File.write(path, text.sub(hosted, "child is UIStackView ? listOfHostedViews(below: child) : [child]"))
