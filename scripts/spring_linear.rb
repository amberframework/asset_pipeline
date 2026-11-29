# Turns a spring (Apple's response + damping fraction, mass 1) into a CSS
# linear() easing and a CSS duration, so web and native share one curve.
#   stiffness = (2π / response)^2, damping ratio ζ = damping fraction
#   (Apple's duration/bounce form: response = duration, ζ = 1 - bounce)
# The CSS duration is the time the spring takes to stay within 0.1 % of
# its target.
#
# This is the design guide's reference tool (design-guide/tools/spring_linear.rb).
# UI::DesignTokens::Spring ports the same math to Crystal, and
# spec/web/ui/design_tokens/spring_spec.cr runs this script to check the
# Crystal values point by point.
#
#   /usr/bin/ruby scripts/spring_linear.rb            # the three token springs, as text
#   /usr/bin/ruby scripts/spring_linear.rb --json     # the same, as JSON
#   /usr/bin/ruby scripts/spring_linear.rb --json --response 0.4 --damping 0.7
require "json"

SPRINGS = {
  "spring-smooth"      => { response: 0.50, damping: 1.00 }, # SwiftUI .smooth / Spring(duration: 0.5, bounce: 0)
  "spring-snappy"      => { response: 0.30, damping: 0.85 }, # ours: duration 0.3, bounce 0.15
  "spring-interactive" => { response: 0.15, damping: 0.86 }, # SwiftUI interactiveSpring defaults
}
EPSILON = 0.001
POINTS = 20

def position(t, response, zeta)
  w0 = 2 * Math::PI / response
  if zeta >= 1.0
    1 - (1 + w0 * t) * Math.exp(-w0 * t)
  else
    wd = w0 * Math.sqrt(1 - zeta**2)
    1 - Math.exp(-zeta * w0 * t) * (Math.cos(wd * t) + (zeta * w0 / wd) * Math.sin(wd * t))
  end
end

def settle_time(response, zeta, epsilon)
  step = 0.0005
  t = 4.0
  t -= step while t > 0 && (position(t, response, zeta) - 1).abs < epsilon
  t + step
end

def time_to(response, zeta, fraction)
  t = 0.0
  t += 0.0005 while position(t, response, zeta) < fraction
  t
end

def describe_spring(response, zeta)
  settle = settle_time(response, zeta, EPSILON)
  peak = (0..2000).map { |i| position(settle * i / 2000.0, response, zeta) }.max
  values = (0..POINTS).map do |i|
    i == POINTS ? 1.0 : position(settle * i.to_f / POINTS, response, zeta)
  end
  stops = values.each_with_index.map do |v, i|
    i.zero? || i == POINTS ? format("%.3f", v).sub(/\.?0+$/, "") : format("%.3f", v)
  end
  {
    "response" => response,
    "damping_fraction" => zeta,
    "ninety_percent_ms" => (time_to(response, zeta, 0.9) * 1000).round,
    "settle_ms" => (settle * 1000).round,
    "overshoot_percent" => ((peak - 1) * 100).round(1),
    "stops" => values,
    "linear" => "linear(#{stops.join(', ')})",
  }
end

json = ARGV.delete("--json")
response = ARGV.index("--response")&.then { |i| Float(ARGV[i + 1]) }
damping = ARGV.index("--damping")&.then { |i| Float(ARGV[i + 1]) }
springs = response && damping ? { "spring" => { response: response, damping: damping } } : SPRINGS

described = springs.to_h { |name, s| [name, describe_spring(s[:response], s[:damping])] }

if json
  puts JSON.generate(described)
else
  described.each do |name, d|
    puts name
    puts "  response #{d['response']} s, damping fraction #{d['damping_fraction']}"
    puts "  90 % of the way: #{d['ninety_percent_ms']} ms"
    puts "  settles within 0.1 %: #{d['settle_ms']} ms (CSS duration)"
    puts "  overshoot: #{d['overshoot_percent']} %"
    puts "  #{d['linear']}"
  end
end
