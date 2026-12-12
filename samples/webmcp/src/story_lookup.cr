# A lookup in the sample editor's one visible project.
struct StoryLookup
  include JSON::Serializable
  include JSON::Serializable::Strict

  getter story_id : UInt8
end
