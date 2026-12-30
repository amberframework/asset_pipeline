# Measure visible changes independently of the two app clocks.
module Alignment
  module_function

  def transition(frames)
    raise ArgumentError, "Missing picture change" if frames.first == frames.last
    distance = ->(a, b) { a.bytes.each_with_index.sum { |v, i| (v - b.getbyte(i)).abs } }
    frames.index { |frame| distance.call(frame, frames.last) < distance.call(frame, frames.first) }
  end

  def cuts(path)
    filters = "fps=30,scale=72:80,crop=72:64:0:8,format=gray"
    data = IO.popen(["ffmpeg", "-v", "error", "-xerror", "-i", path, "-an", "-vf", filters, "-f", "rawvideo", "-"], "rb", &:read)
    raise "Decoder failed" unless $?.success?
    size = 72 * 64
    [5, 10, 15, 20, 25].map do |second|
      start = (second - 2) * 30
      raise "Short recording" if data.bytesize < size * (start + 120)
      start + transition(Array.new(120) { |i| data.byteslice(size * (start + i), size) })
    end
  end

  def offset(differences)
    raise ArgumentError, "Expected five changes" unless differences.size == 5
    center = (differences.minmax.sum / 2.0).round
    if center.abs > 30 || differences.any? { |v| (v - center).abs > 9 }
      raise ArgumentError, "Cannot align with one trim: #{differences}"
    end
    center
  end
end

if $PROGRAM_NAME == __FILE__
  mac, phone = %w[mac iphone].map { |name| Alignment.cuts(File.join(ARGV.fetch(0), "#{name}.mp4")) }
  shift = Alignment.offset(mac.zip(phone).map { |a, b| b - a })
  warn "Visible changes at 30 Hz: Mac #{mac}, iPhone #{phone}, offset #{shift}"
  puts [[-shift, 0].max / 30.0, [shift, 0].max / 30.0].join(" ")
end
