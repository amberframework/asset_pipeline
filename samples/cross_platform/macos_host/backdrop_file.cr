require "json"

# Finds the picture the HIG showcase draws behind a component.
#
# `decide` holds the whole choice as a function from values to values.
# `path_for` reads the worklist and the folder and asks it.
module BackdropFile
  # The two reasons for which no backdrop can be looked up.
  class Error < Exception
  end

  # Raised when a page names a backdrop and none has been generated yet.
  class NotGenerated < Error
  end

  # Raised when the worklist, which names the backdrops, is not there.
  class WorklistMissing < Error
  end

  # The rules of the choice. Every decision names the one that made it.
  enum Rule
    NoBackdropNamed
    NothingGenerated
    MacosPictureFirst
    SharedPictureNext
    AppearanceNotMade

    # The rule as a sentence, for the message of a failed proof.
    def in_plain_words : String
      case self
      in .no_backdrop_named?   then "a page that names no backdrop, or an empty one, is drawn without a backdrop"
      in .nothing_generated?   then "a page that names a backdrop stops the run while no picture is generated"
      in .macos_picture_first? then "the macOS picture for the appearance comes first"
      in .shared_picture_next? then "the shared picture for the appearance comes when there is no macOS one"
      in .appearance_not_made? then "a generated set without this appearance means no backdrop"
      end
    end
  end

  # One kind of picture a backdrop can have, with the rule that chooses it.
  record Preference, rule : Rule, separator : String do
    # The file name of the backdrop *stem* for one *appearance*.
    def file_name(stem : String, appearance : String) : String
      "#{stem}#{separator}#{appearance}.png"
    end
  end

  # The order of preference: the first of these that is generated is used.
  LIST_OF_PREFERENCES = [
    Preference.new(Rule::MacosPictureFirst, "-macos-"),
    Preference.new(Rule::SharedPictureNext, "-"),
  ]

  # The rule that applied, and the chosen file name when there is one.
  record Decision, rule : Rule, file_name : String? = nil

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

  # Chooses among *list_of_pictures*, the generated file names, for a page whose
  # backdrop is *stem*. An unknown *appearance* has no picture.
  def self.decide(stem : String?, appearance : String, list_of_pictures : Array(String)) : Decision
    return Decision.new(Rule::NoBackdropNamed) if stem.nil? || stem.empty?
    return Decision.new(Rule::NothingGenerated) if list_of_pictures.empty?

    LIST_OF_PREFERENCES.each do |preference|
      file_name = preference.file_name(stem, appearance)
      return Decision.new(preference.rule, file_name) if list_of_pictures.includes?(file_name)
    end
    Decision.new(Rule::AppearanceNotMade)
  end

  # Returns the backdrop of page *slug* for *appearance*, or `nil` when the page
  # is drawn without one. A page the worklist does not list has none.
  # *callers_picture* (`HIG_BACKDROP_PATH`) wins unless it is `nil` or empty.
  #
  # The PNG files are build output. Raises `NotGenerated`, with the command that
  # makes them, when the page needs one and *directory* is missing or holds none.
  # Raises `WorklistMissing` when there is no file at *worklist_path*.
  def self.path_for(slug : String, appearance : String, worklist_path : String, directory : String, callers_picture : String? = nil) : String?
    return callers_picture if callers_picture && !callers_picture.empty?
    raise WorklistMissing.new("Worklist not found: #{worklist_path}") unless File.file?(worklist_path)

    worklist = File.open(worklist_path) { |file| Worklist.from_json(file) }
    page = worklist.pages.find { |listed_page| listed_page.slug == slug }
    return nil unless page

    decision = decide(page.backdrop, appearance, pictures_in(directory))
    if decision.rule.nothing_generated?
      raise NotGenerated.new("no backdrops in #{directory}; run: python3 #{File.join(directory, "generate_backdrops.py")}")
    end
    file_name = decision.file_name
    file_name ? File.join(directory, file_name) : nil
  end

  private def self.pictures_in(directory : String) : Array(String)
    return [] of String unless Dir.exists?(directory)
    Dir.children(directory).select(&.ends_with?(".png"))
  end
end
