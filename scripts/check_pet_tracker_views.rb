# The tutorial is a consumer of the public view catalog. Keep its application
# code independent of native handles, renderer implementation and CSS values.
module PetTrackerViews
  PUBLIC = %w[View Gap VStack HStack ZStack Grid Spacer ScrollView Card Label Button IconButton
              TextField SecureField SearchField TextArea SegmentedControl Toggle Slider
              Stepper NavigationStack NavigationSplitView TabView Sheet ConfirmationDialog
              Alert Skeleton Avatar Image Divider Icon Alignment
              Grid::Column TabView::Tab Icon::Glyph DesignTokens::Tokens DesignTokens::Amber
              MountedScreen MountedScreen::Routes Web::Renderer AppKit::Renderer UIKit::Renderer].freeze
  ENUM_VALUE = /\A(?:Icon::Glyph|View::Presentation|Alignment|Gap)::[A-Z]\w*\z/
  RULES = {
    "use layout and spacing roles" => /\b(?:x|y|w|h|width|height|frame|bounds|offset|insets?|padding|spacing|minimum_width|minimum_height|maximum_width|maximum_height)\s*(?:=|:)|\.(?:box|frame|offset|position|set_frame|move_to)\b/,
    "use the brand palette" => /#[0-9a-f]{3,8}\b|\b(?:rgba?|hsla?)\s*\(|\.(?:fill|tint|border|color|text_color|background|foreground_color|corner_radius|shadow_radius)\s*=|["'](?:ink|accent|surface|muted|soft|terminal|fieldLine|amberLine|greenLine|white|black|red|green|blue|link|dangerEnd|#\h+)["']/i,
    "use a text role" => /\b(?:Fraunces|Manrope|Helvetica|Arial|SF Mono|SF Pro|font_family|font_size)\b|\.font\s*=/i,
    "no private renderer or alternate toolkit" => /(?:\b(?:lib|abstract class|macro)\s+\w+|\b(?:NSView|UIView|CALayer|NativeView)\b|\brequire\s+["'][^"']*\/(?:native|renderers)\/|::(?:Native|LibObjCBridge|Paper)\b)/,
    "positional coordinates" => /(?:\d+(?:\.\d+)?,\s*){3}\d+|\b(?:VStack|HStack|Spacer|Grid|Skeleton)\.new\(\s*\d/
  }.freeze

  TREE = /\bUI::(?:VStack|HStack|Grid|Card|NavigationStack)\.new/

  def self.check_files(sources)
    failures = sources.flat_map do |file, source|
      errors(source, require_tree: false).map { |message| "#{file}:#{message}" }
    end
    failures << "#{sources.keys.join(', ')}: build a public UI::View tree" unless sources.values.any? { |source| TREE.match?(source) }
    failures
  end

  def self.errors(source, require_tree: true)
    failures = []
    source.lines.each_with_index do |line, index|
      next if line.strip.start_with?("#")
      line.scan(/\bUI::(\w+(?:::\w+)*)/).flatten.each do |name|
        next if PUBLIC.include?(name) || ENUM_VALUE.match?(name)
        failures << "#{index+1} UI::#{name} is outside the public tutorial catalog"
      end
      RULES.each { |message, pattern| failures << "#{index+1} #{message}" if pattern.match?(line) }
    end
    failures << "build a public UI::View tree" if require_tree && !TREE.match?(source)
    failures
  end
end

if $PROGRAM_NAME == __FILE__
  files = ARGV.empty? ? Dir["samples/pet_tracker/**/*.cr"].sort : ARGV
  abort "No Pet Tracker sources" if files.empty?
  sources = files.map { |file| [file, file == "-" ? STDIN.read : File.read(file)] }.to_h
  errors = PetTrackerViews.check_files(sources)
  abort errors.join("\n") unless errors.empty?
  puts "Pet Tracker public UI check passed (#{files.size} files)"
end
