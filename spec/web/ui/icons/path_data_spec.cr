require "spec"
require "../../../../src/ui/icons/path_data"

private def point(x : Float64, y : Float64) : UI::Icons::Point
  UI::Icons::Point.new(x, y)
end

private def end_point(segment : UI::Icons::Segment) : UI::Icons::Point
  if segment.is_a?(UI::Icons::ClosePath)
    raise "a close has no end point"
  else
    segment.to
  end
end

describe UI::Icons::PathData do
  describe ".parse" do
    it "reads absolute and relative moves and lines" do
      segments = UI::Icons::PathData.parse("M12 5v14M5 12h14")
      segments.should eq([
        UI::Icons::MoveTo.new(point(12, 5)), UI::Icons::LineTo.new(point(12, 19)),
        UI::Icons::MoveTo.new(point(5, 12)), UI::Icons::LineTo.new(point(19, 12)),
      ] of UI::Icons::Segment)
    end

    it "treats pairs after a move as lines" do
      segments = UI::Icons::PathData.parse("m6.5 9.5 5.5 5.5 5.5-5.5")
      segments.map { |segment| end_point(segment) }.should eq([point(6.5, 9.5), point(12, 15), point(17.5, 9.5)])
      segments[1].should be_a(UI::Icons::LineTo)
    end

    it "reads compact numbers such as .7.3 and 1.5-1.4" do
      segments = UI::Icons::PathData.parse("M1 1l.7.3l1.5-1.4")
      end_point(segments[1]).should eq(point(1.7, 1.3))
      end_point(segments[2]).x.should be_close(3.2, 1e-9)
      end_point(segments[2]).y.should be_close(-0.1, 1e-9)
    end

    it "closes back to the subpath start" do
      segments = UI::Icons::PathData.parse("M5 4.5h14v10.8l-4.7 4.7H5zm9.3 15.5v-4.7")
      segments[5].should be_a(UI::Icons::ClosePath)
      # The relative move after z starts from the subpath start (5, 4.5).
      end_point(segments[6]).should eq(point(14.3, 20))
      end_point(segments[7]).y.should be_close(15.3, 1e-9)
    end

    it "mirrors the previous control point for S" do
      segments = UI::Icons::PathData.parse("M0 0C1 1 2 1 3 0S5 -1 6 0")
      smooth = segments[2].as(UI::Icons::CurveTo)
      smooth.first_control.should eq(point(4, -1))
      smooth.to.should eq(point(6, 0))
    end

    it "turns an arc into cubic curves that end on the arc's end point" do
      segments = UI::Icons::PathData.parse("M3.3 12a8.7 8.7 0 1 0 17.4 0")
      curves = segments[1..]
      curves.all?(UI::Icons::CurveTo).should be_true
      curves.size.should eq(2)
      end_point(curves.last).should eq(point(20.7, 12))
      # The half circle's lowest point lies on the circle.
      end_point(curves.first).y.should be_close(20.7, 1e-6)
    end

    it "places a quarter circle's control points on the standard handle" do
      curve = UI::Icons::PathData.parse("M10 0a10 10 0 0 1 10 10")[1].as(UI::Icons::CurveTo)
      handle = 10 * 4.0 / 3.0 * Math.tan(Math::PI / 8)
      curve.first_control.x.should be_close(10 + handle, 1e-9)
      curve.first_control.y.should be_close(0, 1e-9)
      curve.second_control.x.should be_close(20, 1e-9)
      curve.second_control.y.should be_close(10 - handle, 1e-9)
    end

    it "rotates an elliptical arc" do
      # An ellipse 4 wide and 2 tall turned 90 degrees reaches 2 to the side.
      curves = UI::Icons::PathData.parse("M0 0a4 2 90 0 1 0 8")[1..]
      widest = curves.map { |segment| end_point(segment).x.abs }.max
      widest.should be_close(2, 1e-6)
      end_point(curves.last).should eq(point(0, 8))
    end

    it "scales up radii too small to reach the end point" do
      curves = UI::Icons::PathData.parse("M0 0a1 1 0 0 1 10 0")[1..]
      end_point(curves.last).should eq(point(10, 0))
      # The radius grows to 5; with the sweep flag set the half circle passes
      # through the point above the chord's middle (y grows downward).
      end_point(curves.first).x.should be_close(5, 1e-6)
      end_point(curves.first).y.should be_close(-5, 1e-6)
    end

    it "draws a line for an arc with a zero radius" do
      segments = UI::Icons::PathData.parse("M1 1a0 3 0 0 1 4 4")
      segments[1].should eq(UI::Icons::LineTo.new(point(5, 5)))
    end

    it "gives S after an arc no control point to mirror" do
      segments = UI::Icons::PathData.parse("M0 0a5 5 0 0 1 5 5s5 5 5 0")
      smooth = segments.last.as(UI::Icons::CurveTo)
      smooth.first_control.should eq(point(5, 5))
    end

    it "raises on numbers after Z instead of looping" do
      expect_raises(UI::Icons::PathDataError, /follows Z/) do
        UI::Icons::PathData.parse("M0 0Z 5 5")
      end
    end

    it "reads packed arc flags" do
      packed = UI::Icons::PathData.parse("M10 14a4 4 0 005.7 0")
      spaced = UI::Icons::PathData.parse("M10 14a4 4 0 0 0 5.7 0")
      packed.should eq(spaced)
    end

    it "raises on data that does not start with a command" do
      expect_raises(UI::Icons::PathDataError, /must start with a command/) do
        UI::Icons::PathData.parse("12 5")
      end
    end

    it "raises on an unknown command" do
      expect_raises(UI::Icons::PathDataError, /unknown path command/) do
        UI::Icons::PathData.parse("M1 1K2 2")
      end
    end
  end
end

describe UI::Icons::PathData do
  describe ".parse" do
    it "reads an arc command" do
      UI::Icons::PathData.parse("M0 0A5 5 0 0 1 10 0").size.should be > 1
    end

    context "at the boundary: arc flags 0 and 1" do
      it "accepts both flags" do
        UI::Icons::PathData.parse("M0 0A5 5 0 0 0 10 0").size.should be > 1
        UI::Icons::PathData.parse("M0 0A5 5 0 1 1 10 0").size.should be > 1
      end
    end

    context "just past the boundary: flag 2 and a minus sign" do
      it "refuses each with PathDataError" do
        expect_raises(UI::Icons::PathDataError, /arc flag must be 0 or 1/) { UI::Icons::PathData.parse("M0 0A5 5 0 2 0 10 0") }
        expect_raises(UI::Icons::PathDataError, /arc flag must be 0 or 1/) { UI::Icons::PathData.parse("M0 0A5 5 0 0 -1 10 0") }
      end
    end
  end
end
