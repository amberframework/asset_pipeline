# A streaming client cannot supply the document again after Amber reaches EOF.
class StoryBody < IO::Memory
  getter? exhausted = false

  # Records EOF and fails the next read.
  def read(slice : Bytes) : Int32
    return 0 if slice.empty?
    raise IO::Error.new("Read the story body after EOF") if exhausted?
    count = super
    @exhausted = count == 0
    count
  end
end
