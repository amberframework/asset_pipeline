# The tutorial is a consumer of the public view catalog. Keep its application
# code independent of native handles, renderer implementation and CSS values.
module PetTrackerViews
  PUBLIC = %w[View Gap VStack HStack ZStack Grid Spacer ScrollView Card Label Button IconButton
              TextField SecureField SearchField TextArea SegmentedControl Toggle Slider
              Stepper NavigationStack NavigationSplitView TabView Sheet ConfirmationDialog
              Alert Skeleton Avatar Image Divider Icon Alignment
              Grid::Column TabView::Tab Icon::Glyph DesignTokens::Tokens DesignTokens::Amber
              MountedScreen Web::Renderer AppKit::Renderer UIKit::Renderer].freeze
  ENUM_VALUE = /\A(?:Icon::Glyph|View::Presentation|Alignment|Gap)::[A-Z]\w*\z/
  RULES = {
    "use layout and spacing roles" => /\b(?:x|y|w|h|width|height|frame|bounds|offset|insets?|padding|spacing|minimum_width|minimum_height|maximum_width|maximum_height)\s*(?:=|:)|\.(?:box|frame|offset|position|set_frame|move_to)\b/,
    "use the brand palette" => /#[0-9a-f]{3,8}\b|\b(?:rgba?|hsla?)\s*\(|\.(?:fill|tint|border|color|text_color|background|foreground_color|corner_radius|shadow_radius)\s*=|["'](?:ink|accent|surface|muted|soft|terminal|fieldLine|amberLine|greenLine|white|black|red|green|blue|link|dangerEnd|#\h+)["']/i,
    "use a text role" => /\b(?:Fraunces|Manrope|Helvetica|Arial|SF Mono|SF Pro|font_family|font_size)\b|\.font\s*=/i,
    "no private renderer or alternate toolkit" => /(?:\b(?:lib|abstract class|macro)\s+\w+|\b(?:NSView|UIView|CALayer|NativeView)\b|\brequire\s+["'][^"']*\/(?:native|renderers)\/|::(?:Native|LibObjCBridge|Paper)\b)/,
    "positional coordinates" => /(?:\d+(?:\.\d+)?,\s*){3}\d+|\b(?:VStack|HStack|Spacer|Grid|Skeleton)\.new\(\s*\d/
  }.freeze

  def self.errors(source)
    failures = []
    source.lines.each_with_index do |line, index|
      next if line.strip.start_with?("#")
      line.scan(/\bUI::(\w+(?:::\w+)*)/).flatten.each do |name|
        next if PUBLIC.include?(name) || ENUM_VALUE.match?(name)
        failures << "#{index+1} UI::#{name} is outside the public tutorial catalog"
      end
      RULES.each { |message, pattern| failures << "#{index+1} #{message}" if pattern.match?(line) }
    end
    failures << "build a public UI::View tree" unless /\bUI::(?:VStack|HStack|Grid|Card|NavigationStack)\.new/.match?(source)
    failures
  end
end

if $PROGRAM_NAME == __FILE__
  files = ARGV.empty? ? Dir["samples/pet_tracker/**/*.cr"].sort : ARGV
  abort "No Pet Tracker sources" if files.empty?
  app = files.map { |file| file == "-" ? STDIN.read : File.read(file) }.join("\n")
  errors = PetTrackerViews.errors(app)
  abort errors.join("\n") unless errors.empty?
  puts "Pet Tracker public UI check passed (#{files.size} files)"
end
