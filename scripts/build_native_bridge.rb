# build_native_bridge.rb: builds asset_pipeline's Apple bridge for one platform.
#
#   /usr/bin/ruby scripts/build_native_bridge.rb --platform macos --minimum-os 26.0 --output DIR [--swiftkit]
#
# Platforms: macos, ios-simulator, ios.
#
# Compiles every src/ui/native/objc_bridge*.m source and swiftkit_bridge.m
# for the platform and archives them into DIR/libasset_pipeline_bridge.a.
# The archive is the only bridge input an app links: the linker pulls just the
# members the app's Crystal code calls, and the `@[Link(framework: ...)]`
# annotations on the matching `lib` blocks add each member's frameworks. With
# --swiftkit it also builds AssetPipelineSwiftKit into
# DIR/libAssetPipelineSwiftKit.a. SwiftKit's facade classes are looked up by
# name at run time, so that archive is force-loaded.
#
# Prints the --link-flags value for crystal-alpha on its last line.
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

options = {swiftkit: false}
OptionParser.new do |opts|
  opts.banner = "usage: build_native_bridge.rb --platform NAME --minimum-os VERSION --output DIR [--swiftkit]"
  opts.on("--platform NAME", PLATFORMS.keys) { |value| options[:platform] = value }
  opts.on("--minimum-os VERSION", /\A\d+\.\d+\z/) { |value| options[:minimum_os] = value }
  opts.on("--output DIR") { |value| options[:output] = File.expand_path(value) }
  opts.on("--swiftkit", "also build AssetPipelineSwiftKit") { options[:swiftkit] = true }
end.parse!

%i[platform minimum_os output].each do |key|
  abort "missing --#{key.to_s.tr("_", "-")}" unless options[key]
end

platform = PLATFORMS.fetch(options[:platform])
triple = platform[:triple].call(options[:minimum_os])
output = options[:output]
object_dir = File.join(output, "obj")

def run(*command)
  out, status = Open3.capture2e(*command)
  return out if status.success?
  warn out
  abort "failed: #{command.join(" ")}"
end

sdk_path = run("xcrun", "--sdk", platform[:sdk], "--show-sdk-path").strip

FileUtils.rm_rf(object_dir)
FileUtils.mkdir_p(object_dir)

sources = Dir[File.join(NATIVE_DIR, "objc_bridge*.m")].sort + [File.join(NATIVE_DIR, "swiftkit_bridge.m")]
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

if options[:swiftkit]
  scratch = File.join(output, "swiftkit")
  # Plain `swift`, not `xcrun --sdk`: SDKROOT would point the package
  # manifest build at the target SDK instead of the host.
  run("swift", "build", "-c", "release",
    "--package-path", SWIFTKIT_PACKAGE, "--scratch-path", scratch,
    "--triple", triple, "--sdk", sdk_path)
  built = Dir[File.join(scratch, "*", "release", SWIFTKIT_ARCHIVE_NAME)].first
  abort "swift build produced no #{SWIFTKIT_ARCHIVE_NAME}" unless built
  swiftkit_archive = File.join(output, SWIFTKIT_ARCHIVE_NAME)
  FileUtils.cp(built, swiftkit_archive)
  link_flags << "-Wl,-force_load,#{swiftkit_archive}"
end

puts link_flags.join(" ")
