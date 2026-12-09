# Fetches one reference image for the apple-hig or apple-platform-guide skill,
# checks it against the skill's image_index.json, and prints its local path.
#
#   crystal-alpha run scripts/fetch_skill_image.cr -- <skill> <image>
#   crystal-alpha run scripts/fetch_skill_image.cr -- apple-hig buttons-roles-alert.png
#   crystal-alpha run scripts/fetch_skill_image.cr -- apple-platform-guide validation/screenshots/buttons-macos-light.png
#
# Images are kept once per machine under
# ~/Library/Caches/asset_pipeline/skill-images/<version>/<skill>/<path>
# (SKILL_IMAGES_CACHE_ROOT overrides the root; SKILL_IMAGES_SKILLS_ROOT and
# SKILL_IMAGES_SOURCE_CONFIG point at another skills folder and source file). The source is base_url in
# scripts/skill_images/source.json; until it is set, the command stops with
# a message and exit status 1.
#
# Maintainers regenerating an image set write a new index with:
#
#   crystal-alpha run scripts/fetch_skill_image.cr -- --write-index <skill> <version> <folder>...
require "./skill_images/skill_images"

# Standard output carries only the image path, so log lines go to standard error.
Log.setup(:info, Log::IOBackend.new(STDERR))

USAGE = <<-TEXT
  usage: crystal-alpha run scripts/fetch_skill_image.cr -- <skill> <image>
         crystal-alpha run scripts/fetch_skill_image.cr -- --write-index <skill> <version> <folder>...
  TEXT

def default_cache_root : String
  File.join(Path.home.to_s, "Library", "Caches", "asset_pipeline", "skill-images")
end

def env_path_or(key : String, default : String) : String
  if override = ENV[key]?
    return override unless override.empty?
  end
  default
end

def write_index(arguments : Array(String)) : Nil
  skill, image_set_version = arguments[0], arguments[1]
  list_of_folders = arguments[2..]
  skill_folder = File.join(env_path_or("SKILL_IMAGES_SKILLS_ROOT", SkillImages::SKILLS_ROOT), skill)
  index = SkillImages::WriteImageIndex.new(skill_folder, list_of_folders, image_set_version).perform
  STDOUT.puts "wrote #{index.list_of_images.size} entries to #{File.join(skill_folder, SkillImages::INDEX_FILE_NAME)}"
end

def fetch_image(skill : String, image_name : String) : Nil
  index = SkillImages::ImageIndex.load(skill, env_path_or("SKILL_IMAGES_SKILLS_ROOT", SkillImages::SKILLS_ROOT))
  entry = index.find(image_name)
  source = SkillImages::Source.load(env_path_or("SKILL_IMAGES_SOURCE_CONFIG", SkillImages::SOURCE_CONFIG_PATH))
  cached_path = SkillImages::FetchOneImage.new(index, entry, source, env_path_or("SKILL_IMAGES_CACHE_ROOT", default_cache_root)).perform
  STDOUT.puts cached_path
end

begin
  if ARGV.first? == "--write-index" && ARGV.size >= 4
    write_index(ARGV[1..])
  elsif ARGV.size == 2 && !ARGV.first.starts_with?("-")
    fetch_image(ARGV[0], ARGV[1])
  else
    STDERR.puts USAGE
    exit 2
  end
rescue error : SkillImages::Error
  STDERR.puts "fetch_skill_image: #{error.message}"
  exit 1
end
