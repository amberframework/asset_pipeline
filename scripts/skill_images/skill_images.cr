require "digest/sha256"
require "file_utils"
require "http/client"
require "json"
require "uri"

# Reference images for the `apple-hig` and `apple-platform-guide` skills.
#
# The images live outside the repository. Each skill carries an
# `image_index.json` that names every image with its sha256 and size, and
# `scripts/fetch_skill_image.cr` pulls one image on request from the source in
# `scripts/skill_images/source.json`, checks it against the index, and keeps it
# once per machine under the cache root (by default
# `~/Library/Caches/asset_pipeline/skill-images/<version>/<skill>/<path>`).
module SkillImages
  Log = ::Log.for(self)

  SOURCE_CONFIG_PATH = File.expand_path("source.json", __DIR__)
  SKILLS_ROOT        = File.expand_path("../../.claude/skills", __DIR__)
  INDEX_FILE_NAME    = "image_index.json"
  IMAGE_EXTENSIONS   = {".png", ".jpg", ".jpeg", ".gif", ".svg", ".webp"}

  # Base class for every error this tool raises.
  class Error < Exception
  end

  # Raised when `source.json` names no source yet.
  class SourceNotConfigured < Error
  end

  # Raised when a skill has no index or the index has no such image.
  class ImageNotFound < Error
  end

  # Raised when downloaded or cached bytes differ from the index.
  class VerificationFailed < Error
  end

  # Raised when the source cannot be reached or does not return the image.
  class DownloadFailed < Error
  end

  # One image named in a skill's index.
  struct ImageEntry
    include JSON::Serializable

    # Path relative to the skill folder, for example `images/buttons-intro.png`.
    getter path : String
    getter sha256 : String
    getter bytes : Int64

    def initialize(@path : String, @sha256 : String, @bytes : Int64)
    end
  end

  # The list of images one skill refers to, at one pinned image-set version.
  struct ImageIndex
    include JSON::Serializable

    getter image_set_version : String
    getter skill : String
    @[JSON::Field(key: "images")]
    getter list_of_images : Array(ImageEntry)

    def initialize(@image_set_version : String, @skill : String, @list_of_images : Array(ImageEntry))
    end

    # Reads `<skills_root>/<skill>/image_index.json`.
    def self.load(skill : String, skills_root : String = SKILLS_ROOT) : ImageIndex
      unless skill.matches?(/\A[a-z0-9][a-z0-9-]*\z/)
        raise ImageNotFound.new("#{skill.inspect} is not a skill name")
      end
      index_path = File.join(skills_root, skill, INDEX_FILE_NAME)
      unless File.file?(index_path)
        raise ImageNotFound.new("skill #{skill} has no #{INDEX_FILE_NAME} (looked in #{index_path})")
      end
      from_json(File.read(index_path))
    end

    # Finds an image by its path in the skill (`images/x.png`) or by its file
    # name alone (`x.png`) when that name is unique in the index.
    def find(image_name : String) : ImageEntry
      exact_match = list_of_images.find { |entry| entry.path == image_name }
      return exact_match if exact_match

      list_of_matches = list_of_images.select { |entry| File.basename(entry.path) == image_name }
      if list_of_matches.size == 1
        return list_of_matches.first
      elsif list_of_matches.size > 1
        paths = list_of_matches.map(&.path).join(", ")
        raise ImageNotFound.new("#{image_name} names more than one image in #{skill}: #{paths}; give the full path")
      end
      raise ImageNotFound.new("#{skill} has no image #{image_name}")
    end
  end

  # Where images are fetched from. `base_url` stays empty until a hosting
  # choice is made; the fetch then stops with `SourceNotConfigured`.
  struct Source
    include JSON::Serializable

    getter base_url : String?

    def initialize(@base_url : String? = nil)
    end

    def self.load(path : String = SOURCE_CONFIG_PATH) : Source
      from_json(File.read(path))
    end

    # The URL of one image: `<base_url>/<version>/<skill>/<path>`.
    def url_for(index : ImageIndex, entry : ImageEntry) : URI
      configured_base = base_url
      if configured_base.nil? || configured_base.strip.empty?
        raise SourceNotConfigured.new(
          "No image source is configured yet, so #{index.skill}/#{entry.path} cannot be fetched. " \
          "The hosting choice for the skill images is waiting on a decision; once it is made, " \
          "set base_url in #{SOURCE_CONFIG_PATH}. The skill's text and image_index.json work without it.")
      end

      base_uri = URI.parse(configured_base.rstrip('/'))
      unless secure_or_loopback?(base_uri)
        raise SourceNotConfigured.new("base_url must use https (plain http is accepted only for localhost): #{configured_base}")
      end
      escaped_segments = [index.image_set_version, index.skill].concat(entry.path.split('/'))
        .map { |segment| URI.encode_path_segment(segment) }
      URI.parse("#{base_uri}/#{escaped_segments.join('/')}")
    end

    private def secure_or_loopback?(uri : URI) : Bool
      return true if uri.scheme == "https"
      uri.scheme == "http" && {"127.0.0.1", "localhost", "::1", "[::1]"}.includes?(uri.host)
    end
  end

  # Returns the local path of one verified image, downloading it into the
  # cache first when the cache does not already hold the right bytes.
  class FetchOneImage
    getter index : ImageIndex
    getter entry : ImageEntry
    getter source : Source
    getter cache_root : String
    # How long to wait for the source to accept the connection.
    getter connect_timeout : Time::Span
    # How long to wait for each read from the source before giving up.
    getter read_timeout : Time::Span

    def initialize(@index : ImageIndex, @entry : ImageEntry, @source : Source, @cache_root : String,
                   @connect_timeout : Time::Span = 10.seconds, @read_timeout : Time::Span = 30.seconds)
    end

    def cached_path : String
      File.join(cache_root, index.image_set_version, index.skill, entry.path)
    end

    def perform : String
      return cached_path if cache_holds_verified_image?

      url = source.url_for(index, entry)
      FileUtils.mkdir_p(File.dirname(cached_path))
      partial_path = "#{cached_path}.partial-#{Process.pid}"
      begin
        download(url, partial_path)
        verify(partial_path, url.to_s)
        File.rename(partial_path, cached_path)
      ensure
        File.delete?(partial_path)
      end
      Log.info { "fetched #{index.skill}/#{entry.path} from #{url}" }
      cached_path
    end

    private def cache_holds_verified_image? : Bool
      return false unless File.file?(cached_path)
      return true if File.size(cached_path) == entry.bytes && SkillImages.sha256_of(cached_path) == entry.sha256

      Log.warn { "cached #{cached_path} does not match the index; fetching it again" }
      File.delete(cached_path)
      false
    end

    private def download(url : URI, destination : String) : Nil
      client = HTTP::Client.new(url)
      client.connect_timeout = connect_timeout
      client.read_timeout = read_timeout
      begin
        client.get(url.request_target) do |response|
          unless response.status_code == 200
            raise DownloadFailed.new("#{url} answered HTTP #{response.status_code}")
          end
          File.open(destination, "wb") do |file|
            copied_bytes = IO.copy(response.body_io, file, entry.bytes + 1)
            if copied_bytes > entry.bytes
              raise VerificationFailed.new("#{url} sent more than the #{entry.bytes} bytes the index records")
            end
          end
        end
      ensure
        client.close
      end
    rescue error : IO::TimeoutError
      raise DownloadFailed.new("#{url} did not answer in time: #{error.message}")
    rescue error : IO::Error | Socket::Error
      raise DownloadFailed.new("could not download #{url}: #{error.message}")
    rescue error : Exception
      raise error unless SkillImages.tls_error?(error)
      raise DownloadFailed.new("could not set up a secure connection to #{url}: #{error.message}")
    end

    private def verify(path : String, origin : String) : Nil
      actual_bytes = File.size(path)
      unless actual_bytes == entry.bytes
        raise VerificationFailed.new("#{origin} is #{actual_bytes} bytes; the index records #{entry.bytes}")
      end
      actual_sha256 = SkillImages.sha256_of(path)
      unless actual_sha256 == entry.sha256
        raise VerificationFailed.new("#{origin} has sha256 #{actual_sha256}; the index records #{entry.sha256}")
      end
    end
  end

  # Writes a skill's image_index.json from the images on disk under the given
  # folders of the skill. Used when the image set is regenerated.
  class WriteImageIndex
    getter skill_folder : String
    getter list_of_image_folders : Array(String)
    getter image_set_version : String

    def initialize(@skill_folder : String, @list_of_image_folders : Array(String), @image_set_version : String)
    end

    def perform : ImageIndex
      list_of_entries = list_of_image_folders.flat_map { |folder| entries_under(folder) }.sort_by!(&.path)
      index = ImageIndex.new(image_set_version, File.basename(skill_folder), list_of_entries)
      File.write(File.join(skill_folder, INDEX_FILE_NAME), index.to_pretty_json + "\n")
      index
    end

    private def entries_under(folder : String) : Array(ImageEntry)
      Dir.glob(File.join(skill_folder, folder, "**", "*"))
        .select { |path| File.file?(path) && IMAGE_EXTENSIONS.includes?(File.extname(path).downcase) }
        .map do |path|
          relative_path = Path[path].relative_to(skill_folder).to_posix.to_s
          ImageEntry.new(relative_path, SkillImages.sha256_of(path), File.size(path).to_i64)
        end
    end
  end

  # Answers whether `error` is a TLS failure. The TLS library differs by
  # toolchain: stock Crystal raises `OpenSSL::SSL::Error`, and the crystal-alpha
  # HTTP client raises `Crystal::Beryl::TLS::Error` unless the program
  # requires `openssl`.
  def self.tls_error?(error : Exception) : Bool
    {% if @top_level.has_constant?("OpenSSL") %}
      return true if error.is_a?(OpenSSL::SSL::Error)
    {% end %}
    {% if Crystal.has_constant?("Beryl") %}
      return true if error.is_a?(Crystal::Beryl::TLS::Error)
    {% end %}
    false
  end

  def self.sha256_of(path : String) : String
    digest = Digest::SHA256.new
    File.open(path, "rb") { |file| digest.update(file) }
    digest.hexfinal
  end
end
