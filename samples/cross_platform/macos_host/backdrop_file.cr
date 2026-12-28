require "json"

# Finds the picture the HIG showcase draws behind a component.
module BackdropFile
  # Raised when a page names a backdrop and none has been generated yet.
  class NotGenerated < Exception
  end

  # The pages of validation/worklist.json, with the two fields read here.
  struct Worklist
    include JSON::Serializable

    getter pages : Array(Page)
  end

  # One HIG page. *backdrop* is a file name without its appearance and `.png`.
  struct Page
    include JSON::Serializable

    getter slug : String
    getter backdrop : String?
  end

  # Returns the backdrop of page *slug* for *appearance*, the macOS picture
  # before the shared one. Returns `nil` for a page without a backdrop and for
  # an appearance its backdrop does not have (lock-screen-amber is dark only).
  #
  # The PNG files are build output. While *directory* holds none, a page that
  # names a backdrop raises `NotGenerated` with the command that makes them.
  def self.path_for(slug : String, appearance : String, worklist : Worklist, directory : String) : String?
    page = worklist.pages.find { |listed_page| listed_page.slug == slug }
    return nil unless page
    stem = page.backdrop
    return nil unless stem

    if Dir.glob(File.join(directory, "*.png")).empty?
      raise NotGenerated.new("no backdrops in #{directory}; run: python3 #{File.join(directory, "generate_backdrops.py")}")
    end

    ["#{stem}-macos-#{appearance}.png", "#{stem}-#{appearance}.png"]
      .map { |name| File.join(directory, name) }
      .find { |path| File.exists?(path) }
  end
end
