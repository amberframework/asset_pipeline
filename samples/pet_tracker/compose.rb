# Compose actual elapsed-time recordings. Do not stretch, trim, shift, blend,
# interpolate, or substitute frames to hide missed cues or dropped samples.
require "fileutils"
paired_only = ARGV.delete("--paired-only")
source, destination = ARGV.map { |path| File.expand_path(path) }
FileUtils.mkdir_p(destination)
Dir.chdir(File.expand_path("../..", __dir__))
font = "samples/cross_platform/fonts/Manrope-Variable.woff2"
beats = [
  [0, "Sign in"], [3.2, "Pets load in"], [6.2, "Open Mochi"],
  [9.6, "Back to the list"], [12, "Add Pip"], [18.8, "Save Pip"],
  [21, "Pip joins the list"], [24, "Mark Pip adopted"],
  [26.4, "Filter to Adopted"], [28.2, "Switch to Ember"]
].freeze

(paired_only ? %w[pet-tracker] : %w[pet-tracker mac iphone]).each do |name|
  both = name == "pet-tracker"
  inputs = (both ? %w[mac iphone] : [name]).flat_map { |p| ["-i", File.join(source, "#{p}.mp4")] }
  # A fixed height keeps the safe areas intact even if the hosted display
  # chooses a smaller window. The recording's aspect ratio is preserved.
  movie = if both
    "[0:v]fps=30,scale=-2:820,setsar=1,pad=iw+16:ih:0:0:0x171311[mac];" \
    "[1:v]fps=30,scale=-2:820,setsar=1[phone];[mac][phone]hstack=inputs=2"
  else
    "[0:v]fps=30,setsar=1"
  end
  captions = beats.each_with_index.map do |(time, text), index|
    stop = beats.fetch(index + 1, [30]).first
    label = format("%02d    %s", index + 1, text)
    "drawtext=fontfile=#{font}:text='#{label}':fontsize=20:fontcolor=0xfffdf9:" \
    "x=(w-text_w)/2:y=h-40:enable='gte(t,#{time})*lt(t,#{stop})'"
  end
  filters = [movie, "pad=iw+32:ih+76:16:16:0x171311", *captions, "format=yuv420p"].join(",")
  system("ffmpeg", "-loglevel", "error", "-y", "-filter_complex_threads", "2", *inputs,
         "-filter_complex", filters, "-an", "-c:v", "libx264", "-threads", "3",
         "-crf", "16", "-preset", "veryfast", "-movflags", "+faststart",
         File.join(destination, "#{name}.mp4")) || abort("Could not compose #{name}")
end
