# Trial, not a fault: the label of a button with an exact height stays on one line.
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Facades/ButtonFacade.swift"
source = File.read(path)
before = "content = AnyView(content.frame(height: exactHeight))"
abort("the line is gone") unless source.include?(before)
File.write(path, source.sub(before, "content = AnyView(content.lineLimit(1).frame(height: exactHeight))"))
