require "spec"
require "json"
require "../../../../src/ui/design_tokens"
require "../../../../src/ui/motion"
require "../../../../src/ui/design_tokens/generators/web_generator"
require "../../../../src/ui/design_tokens/generators/apple_generator"

private REPO_ROOT = File.expand_path("../../../..", __DIR__)

# One spring as `scripts/spring_linear.rb --json` describes it.
private struct RubySpring
  include JSON::Serializable

  getter response : Float64 = 0.0
  getter damping_fraction : Float64 = 0.0
  getter ninety_percent_ms : Int32 = 0
  getter settle_ms : Int32 = 0
  @[JSON::Field(key: "stops")]
  getter list_of_stops : Array(Float64) = [] of Float64
  getter linear : String = ""
end

private def ruby_spring(response : Float64, damping : Float64) : RubySpring
  output = IO::Memory.new
  status = Process.run(
    "/usr/bin/ruby",
    [File.join(REPO_ROOT, "scripts/spring_linear.rb"), "--json", "--response", response.to_s, "--damping", damping.to_s],
    output: output,
    error: Process::Redirect::Inherit,
  )
  raise "spring_linear.rb exited #{status.exit_code}" unless status.success?
  Hash(String, RubySpring).from_json(output.to_s).fetch("spring") { raise "spring_linear.rb printed no spring" }
end

private class SlowMotionBrand < UI::DesignTokens::Brand
  protected def override_motion(scale : UI::DesignTokens::MotionScale) : UI::DesignTokens::MotionScale
    scale.copy_with(duration_fast_ms: 200, spring_snappy: UI::DesignTokens::Spring.new(response_seconds: 0.4, damping_fraction: 0.9))
  end
end

describe UI::DesignTokens::MotionScale do
  scale = UI::DesignTokens::Tokens.default.motion

  it "holds the design guide's durations, holds and delays" do
    scale.duration_instant_ms.should eq(80)
    scale.duration_fast_ms.should eq(150)
    scale.duration_base_ms.should eq(240)
    scale.duration_slow_ms.should eq(420)
    scale.delay_busy_ms.should eq(80)
    scale.hold_busy_min_ms.should eq(300)
    scale.hold_success_ms.should eq(1000)
    scale.stagger_step_ms.should eq(30)
    scale.duration_reduced_motion_ms.should eq(100)
    scale.loop_spin_ms.should eq(1000)
    scale.loop_shimmer_ms.should eq(1200)
    scale.loop_pulse_ms.should eq(1800)
    scale.loop_flow_ms.should eq(2000)
    scale.marquee_pace_ms.should eq(2500)
  end

  it "uses Apple's Core Animation curves" do
    scale.ease_standard.to_css.should eq("cubic-bezier(0.25, 0.1, 0.25, 1)")
    scale.ease_out.to_css.should eq("cubic-bezier(0, 0, 0.58, 1)")
    scale.ease_in.to_css.should eq("cubic-bezier(0.42, 0, 1, 1)")
    scale.ease_emphasized.to_css.should eq("cubic-bezier(0.16, 1, 0.3, 1)")
  end

  it "stores springs as response and damping fraction" do
    scale.spring_smooth.should eq(UI::DesignTokens::Spring.new(response_seconds: 0.5, damping_fraction: 1.0))
    scale.spring_snappy.should eq(UI::DesignTokens::Spring.new(response_seconds: 0.3, damping_fraction: 0.85))
    scale.spring_interactive.should eq(UI::DesignTokens::Spring.new(response_seconds: 0.15, damping_fraction: 0.86))
  end

  it "answers dotted lookups for every token" do
    tokens = UI::DesignTokens::Tokens.default
    tokens.lookup("motion.delay_busy_ms").should eq(80)
    tokens.lookup("motion.hold_success_ms").should eq(1000)
    tokens.lookup("motion.ease_out").should eq("cubic-bezier(0, 0, 0.58, 1)")
    tokens.lookup("motion.spring_smooth").should eq(scale.spring_smooth.css_linear)
    tokens.lookup("motion.spring").should be_nil
  end
end

describe UI::DesignTokens::Spring do
  describe "#css_linear" do
    it "matches the design guide's printed values (spec section 4.3)" do
      scale = UI::DesignTokens::Tokens.default.motion
      scale.spring_smooth.css_linear.should eq("linear(0, 0.079, 0.236, 0.403, 0.551, 0.671, 0.764, 0.833, 0.883, 0.919, 0.945, 0.962, 0.974, 0.983, 0.988, 0.992, 0.995, 0.997, 0.998, 0.998, 1)")
      scale.spring_snappy.css_linear.should eq("linear(0, 0.075, 0.234, 0.411, 0.574, 0.708, 0.811, 0.885, 0.935, 0.968, 0.987, 0.999, 1.004, 1.006, 1.006, 1.005, 1.004, 1.003, 1.002, 1.002, 1)")
      scale.spring_interactive.css_linear.should eq("linear(0, 0.075, 0.233, 0.410, 0.571, 0.704, 0.806, 0.880, 0.930, 0.963, 0.984, 0.996, 1.002, 1.004, 1.005, 1.005, 1.004, 1.003, 1.002, 1.002, 1)")
      scale.spring_smooth.settle_ms.should eq(735)
      scale.spring_snappy.settle_ms.should eq(418)
      scale.spring_interactive.settle_ms.should eq(209)
    end
  end

  describe "cross-check against scripts/spring_linear.rb" do
    [{0.5, 1.0}, {0.3, 0.85}, {0.15, 0.86}, {0.4, 0.7}, {0.8, 1.2}].each do |pair|
      response, damping = pair
      it "agrees point by point to three decimals for response #{response}, damping #{damping}" do
        spring = UI::DesignTokens::Spring.new(response_seconds: response, damping_fraction: damping)
        ruby = ruby_spring(response, damping)
        spring.settle_ms.should eq(ruby.settle_ms)
        (spring.seconds_to_reach(0.9) * 1000).round.to_i.should eq(ruby.ninety_percent_ms)
        spring.linear_stops.size.should eq(ruby.list_of_stops.size)
        spring.linear_stops.zip(ruby.list_of_stops).each do |crystal_value, ruby_value|
          crystal_value.round(3).should eq(ruby_value.round(3))
        end
        spring.css_linear.should eq(ruby.linear)
      end
    end
  end

  describe "native forms" do
    it "derives Core Animation's stiffness and damping and UIKit's bounce" do
      spring = UI::DesignTokens::Spring.new(response_seconds: 0.5, damping_fraction: 1.0)
      spring.mass.should eq(1.0)
      spring.stiffness.should be_close((2 * Math::PI / 0.5) ** 2, 1e-9)
      spring.damping.should be_close(4 * Math::PI * 1.0 / 0.5, 1e-9)
      spring.bounce.should eq(0.0)
      UI::DesignTokens::Spring.new(response_seconds: 0.3, damping_fraction: 0.85).bounce.should be_close(0.15, 1e-9)
    end

    it "reports no overshoot for a critically damped spring and a small one for snappy" do
      UI::DesignTokens::Spring.new(response_seconds: 0.5, damping_fraction: 1.0).overshoot.should eq(0.0)
      UI::DesignTokens::Spring.new(response_seconds: 0.3, damping_fraction: 0.85).overshoot.should be_close(0.006, 0.001)
    end
  end
end

describe UI::Motion do
  it "returns the default tokens as spans" do
    UI::Motion.duration_fast.should eq(150.milliseconds)
    UI::Motion.delay_busy.should eq(80.milliseconds)
    UI::Motion.hold_busy_min.should eq(300.milliseconds)
    UI::Motion.hold_success.should eq(1.second)
    UI::Motion.stagger_step.should eq(30.milliseconds)
    UI::Motion.spring_smooth.settle_duration.should eq(735.milliseconds)
    UI::Motion.ease_standard.control_points.should eq({0.25, 0.1, 0.25, 1.0})
  end

  it "reads a brand's overridden tokens" do
    motion = UI::Motion.for(UI::DesignTokens::Tokens.default.with_brand(SlowMotionBrand.new))
    motion.duration_fast.should eq(200.milliseconds)
    motion.duration_base.should eq(240.milliseconds)
  end
end

describe "motion tokens in the generated files" do
  scale = UI::DesignTokens::Tokens.default.motion
  css = UI::DesignTokens::WebGenerator.generate(UI::DesignTokens::Tokens.default)
  swift = UI::DesignTokens::AppleGenerator.generate_motion(UI::DesignTokens::Tokens.default)
  dist_swift = UI::DesignTokens::AppleGenerator.generate(UI::DesignTokens::Tokens.default)

  durations = {
    "duration-instant"        => {"durationInstant", scale.duration_instant_ms},
    "duration-fast"           => {"durationFast", scale.duration_fast_ms},
    "duration-base"           => {"durationBase", scale.duration_base_ms},
    "duration-slow"           => {"durationSlow", scale.duration_slow_ms},
    "delay-busy"              => {"delayBusy", scale.delay_busy_ms},
    "hold-busy-min"           => {"holdBusyMin", scale.hold_busy_min_ms},
    "hold-success"            => {"holdSuccess", scale.hold_success_ms},
    "stagger-step"            => {"staggerStep", scale.stagger_step_ms},
    "duration-reduced-motion" => {"durationReducedMotion", scale.duration_reduced_motion_ms},
    "loop-spin"               => {"loopSpin", scale.loop_spin_ms},
    "loop-shimmer"            => {"loopShimmer", scale.loop_shimmer_ms},
    "loop-pulse"              => {"loopPulse", scale.loop_pulse_ms},
    "loop-flow"               => {"loopFlow", scale.loop_flow_ms},
    "marquee-pace"            => {"marqueePace", scale.marquee_pace_ms},
  }
  curves = {
    "ease-standard"   => {"easeStandard", scale.ease_standard},
    "ease-out"        => {"easeOut", scale.ease_out},
    "ease-in"         => {"easeIn", scale.ease_in},
    "ease-emphasized" => {"easeEmphasized", scale.ease_emphasized},
  }
  springs = {
    "smooth"      => {"springSmooth", scale.spring_smooth},
    "snappy"      => {"springSnappy", scale.spring_snappy},
    "interactive" => {"springInteractive", scale.spring_interactive},
  }

  it "writes every duration to CSS and Swift from MotionScale" do
    durations.each do |css_name, pair|
      swift_name, ms = pair
      css.should contain("--ap-motion-#{css_name}: #{ms}ms;")
      swift.should contain("public static let #{swift_name}: TimeInterval = #{"%.3f" % (ms / 1000.0)}")
      dist_swift.should contain("public static let #{swift_name}: Double = #{"%.3f" % (ms / 1000.0)}")
    end
  end

  it "writes every curve with the same four numbers on web and native" do
    curves.each do |css_name, pair|
      swift_name, curve = pair
      css.should contain("--ap-motion-#{css_name}: #{curve.to_css};")
      x1, y1, x2, y2 = curve.control_points.map { |value| UI::DesignTokens::MotionFormat.number(value) }
      swift.should contain("public static let #{swift_name} = APSKMotionCurve(x1: #{x1}, y1: #{y1}, x2: #{x2}, y2: #{y2})")
      dist_swift.should contain("public static var #{swift_name}: UnitCurve { .bezier(startControlPoint: UnitPoint(x: #{x1}, y: #{y1}), endControlPoint: UnitPoint(x: #{x2}, y: #{y2})) }")
    end
  end

  it "fixes the easeStandard parity bug: native no longer maps to easeInOut" do
    dist_swift.should_not contain("UnitCurve.easeInOut")
    swift.should_not contain("easeInOut")
  end

  it "writes every spring as linear() plus a duration on the web and as response/damping natively" do
    springs.each do |css_name, pair|
      swift_name, spring = pair
      css.should contain("--ap-motion-spring-#{css_name}: #{spring.css_linear};")
      css.should contain("--ap-motion-spring-#{css_name}-duration: #{spring.settle_ms}ms;")
      swift.should contain("public static let #{swift_name} = APSKMotionSpring(")
      swift.should contain("stiffness: #{"%.6f" % spring.stiffness},")
      swift.should contain("damping: #{"%.6f" % spring.damping},")
      swift.should contain("settleDuration: #{"%.3f" % (spring.settle_ms / 1000.0)}")
    end
    swift.should contain("public func makeAnimation(keyPath: String) -> CASpringAnimation")
    swift.should contain(".spring(response: response, dampingFraction: dampingFraction)")
    swift.should contain("public var bounce: Double { 1 - dampingFraction }")
  end

  it "keeps --ap-motion-spring for one release as an alias of spring-snappy" do
    css.should contain("--ap-motion-spring: var(--ap-motion-spring-snappy);")
    css.should_not contain("linear(0, 0.35 25%, 1.08 70%, 1)")
  end

  it "turns springs and the revert window into the reduced-motion cross-fade" do
    block = css[css.index!("@media (prefers-reduced-motion: reduce)")..]
    block = block[0, block.index!("\n}\n")]
    springs.each_key do |name|
      block.should contain("--ap-motion-spring-#{name}-duration: #{scale.duration_reduced_motion_ms}ms;")
    end
    block.should contain("--ap-motion-duration-slow: #{scale.duration_reduced_motion_ms}ms;")
    block.should contain("--ap-motion-stagger-step: 0ms;")
    block.should_not contain("delay-busy")
    block.should_not contain("hold-")
  end

  it "carries a brand's motion override into both generators" do
    tokens = UI::DesignTokens::Tokens.default.with_brand(SlowMotionBrand.new)
    UI::DesignTokens::WebGenerator.generate(tokens).should contain("--ap-motion-duration-fast: 200ms;")
    UI::DesignTokens::AppleGenerator.generate_motion(tokens).should contain("public static let durationFast: TimeInterval = 0.200")
  end

  it "matches the committed Swift package file" do
    committed = File.read(File.join(REPO_ROOT, "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Tokens/AssetPipelineMotion.swift"))
    swift.should eq(committed)
  end
end
