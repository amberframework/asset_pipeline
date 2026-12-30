# build_native_bridge.rb: builds asset_pipeline's Apple bridge for one platform.
#
#   /usr/bin/ruby scripts/build_native_bridge.rb --platform macos --minimum-os 26.0 --output DIR [--swiftkit]
#     [--swift-build-flags "FLAGS"]
#
# Platforms: macos, ios-simulator, ios.
#
# Compiles every src/ui/native/objc_bridge*.m source, swiftkit_bridge.m and
# app_host.m (the `UI::App.run` host) for the platform and archives them
# into DIR/libasset_pipeline_bridge.a.
# The archive is the only bridge input an app links: the linker pulls just the
# members the app's Crystal code calls, and the `@[Link(framework: ...)]`
# annotations on the matching `lib` blocks add each member's frameworks. With
# --swiftkit it also builds AssetPipelineSwiftKit into
# DIR/libAssetPipelineSwiftKit.a, using only the package versions recorded in
# swift/AssetPipelineSwiftKit/Package.resolved. SwiftKit's facade classes are
# looked up by name at run time, so that archive is force-loaded.
#
# Compiler warnings go to stderr. The --link-flags value for crystal-alpha is
# the only line on stdout.
require "fileutils"
require "open3"
require "optparse"

ROOT = File.expand_path("..", __dir__)
NATIVE_DIR = File.join(ROOT, "src/ui/native")
SWIFTKIT_PACKAGE = File.join(ROOT, "swift/AssetPipelineSwiftKit")
ARCHIVE_NAME = "libasset_pipeline_bridge.a"
SWIFTKIT_ARCHIVE_NAME = "libAssetPipelineSwiftKit.a"

PLATFORMS = {
  "macos"         => {sdk: "macosx", triple: ->(min) { "arm64-apple-macosx#{min}" }},
  "ios-simulator" => {sdk: "iphonesimulator", triple: ->(min) { "arm64-apple-ios#{min}-simulator" }},
  "ios"           => {sdk: "iphoneos", triple: ->(min) { "arm64-apple-ios#{min}" }},
}

options = {swiftkit: false, swift_build_flags: []}
parser = OptionParser.new do |opts|
  opts.banner = "usage: build_native_bridge.rb --platform NAME --minimum-os VERSION --output DIR [--swiftkit]"
  opts.on("--platform NAME", PLATFORMS.keys, "one of: #{PLATFORMS.keys.join(", ")}") { |value| options[:platform] = value }
  opts.on("--minimum-os VERSION", /\A\d+\.\d+\z/, "minimum OS version, for example 26.0") { |value| options[:minimum_os] = value }
  opts.on("--output DIR", "directory for the objects and archives") { |value| options[:output] = File.expand_path(value) }
  opts.on("--swiftkit", "also build AssetPipelineSwiftKit") { options[:swiftkit] = true }
  opts.on("--swift-build-flags FLAGS", "extra swift build flags, space-separated (the tap-latency status check passes --disable-sandbox --disable-keychain)") { |value| options[:swift_build_flags] = value.split }
end

begin
  parser.parse!
rescue OptionParser::ParseError => error
  abort "#{error.message}\n#{parser.help}"
end

%i[platform minimum_os output].each do |key|
  abort "missing --#{key.to_s.tr("_", "-")}\n#{parser.help}" unless options[key]
end

platform = PLATFORMS.fetch(options[:platform])
triple = platform[:triple].call(options[:minimum_os])
output = options[:output]
object_dir = File.join(output, "obj")

# Runs a command and returns its stdout. Its stderr (compiler warnings
# included) is always shown; a failing command stops the build.
def run(*command)
  out, err, status = Open3.capture3(*command)
  warn err unless err.empty?
  abort "failed: #{command.join(" ")}" unless status.success?
  out
end

sdk_path = run("xcrun", "--sdk", platform[:sdk], "--show-sdk-path").strip

FileUtils.rm_rf(object_dir)
FileUtils.mkdir_p(object_dir)

sources = Dir[File.join(NATIVE_DIR, "objc_bridge*.m")].sort +
  [File.join(NATIVE_DIR, "swiftkit_bridge.m"), File.join(NATIVE_DIR, "app_host.m")]
objects = sources.map do |source|
  object = File.join(object_dir, File.basename(source, ".m") + ".o")
  run("xcrun", "--sdk", platform[:sdk], "clang", "-target", triple, "-isysroot", sdk_path,
    "-fno-objc-arc", "-c", source, "-o", object)
  object
end

archive = File.join(output, ARCHIVE_NAME)
FileUtils.rm_f(archive)
run("xcrun", "--sdk", platform[:sdk], "libtool", "-static", "-o", archive, *objects)
link_flags = [archive]

# The latency runner builds only the dependency-free library. SwiftPM
# resolves the snapshot test packages and writes a build plan even when no
# test target is linked. Compile the exact release module in its private
# build folder when the runner requests a sandboxed build.
if options[:swiftkit] && options[:swift_build_flags].include?("--disable-sandbox")
  kit = File.join(SWIFTKIT_PACKAGE, "Sources", "AssetPipelineSwiftKit")
  archive = File.join(output, SWIFTKIT_ARCHIVE_NAME)
  run("xcrun", "swiftc", "-swift-version", "5", "-O", "-whole-module-optimization",
      "-target", triple, "-sdk", sdk_path, "-module-name", "AssetPipelineSwiftKit",
      "-parse-as-library", "-emit-library", "-static", "-o", archive,
      "-module-cache-path", File.join(output, "modules"), *Dir[File.join(kit, "**", "*.swift")].sort)
  link_flags << "-Wl,-force_load,#{archive}"
elsif options[:swiftkit]
  # Plain `swift`, not `xcrun --sdk`: SDKROOT would point the package
  # manifest build at the target SDK instead of the host.
  swift_build = ["swift", "build", "-c", "release", "--force-resolved-versions",
                 "--package-path", SWIFTKIT_PACKAGE, "--scratch-path", File.join(output, "swiftkit"),
                 "--triple", triple, "--sdk", sdk_path, *options[:swift_build_flags]]
  run(*swift_build)
  bin_path = run(*swift_build, "--show-bin-path").strip
  built = File.join(bin_path, SWIFTKIT_ARCHIVE_NAME)
  abort "swift build produced no #{built}" unless File.file?(built)
  swiftkit_archive = File.join(output, SWIFTKIT_ARCHIVE_NAME)
  FileUtils.cp(built, swiftkit_archive)
  link_flags << "-Wl,-force_load,#{swiftkit_archive}"
end

puts link_flags.join(" ")
