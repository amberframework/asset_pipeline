# Trial, not a fault: no filling label, and the outer frame as smallest and largest height.
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Facades/ButtonFacade.swift"
source = File.read(path)
{"let labelMaxHeight: CGFloat? = exactHeight == nil ? nil : .infinity" => "let labelMaxHeight: CGFloat? = nil", "content = AnyView(content.frame(height: exactHeight))" => "content = AnyView(content.frame(minHeight: exactHeight, maxHeight: exactHeight))"}.each do |before, after|
  abort("the line is gone: #{before}") unless source.include?(before)
  source = source.sub(before, after)
end
File.write(path, source)
