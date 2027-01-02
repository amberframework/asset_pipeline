# Trial, not a fault: the label of a button with an exact height no longer fills that height.
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Facades/ButtonFacade.swift"
source = File.read(path)
before = "let labelMaxHeight: CGFloat? = exactHeight == nil ? nil : .infinity"
abort("the line is gone") unless source.include?(before)
File.write(path, source.sub(before, "let labelMaxHeight: CGFloat? = nil"))
