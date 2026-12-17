# Only the fields visible to the sample editor are returned.
struct StorySummary
  include JSON::Serializable

  def initialize(@story_id : UInt8, @title : String)
  end
end
