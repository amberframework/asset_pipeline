# Uses the editor's current story when the caller omits the ID.
struct StoryPreview
  include JSON::Serializable
  include JSON::Serializable::Strict

  getter story_id : UInt8 = 255_u8
end
