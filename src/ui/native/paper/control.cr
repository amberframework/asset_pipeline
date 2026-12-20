require "./theme"

# A small retained control tree for the AppKit and UIKit Paper hosts.
# All coordinates are local to the parent, in fractional logical points.
class UI::Native::Paper
  include JSON::Serializable
  getter kind : String, x : Float64, y : Float64, w : Float64, h : Float64
  property fill = "", border = "", action = "", icon = "", text = "", tone = "ink", align = "left", face = "bold"
  property size = 14.0, radius = 0.0, focused = false
  getter children = [] of Paper

  def initialize(@kind, x : Number, y : Number, w : Number, h : Number)
    @x, @y, @w, @h = x.to_f, y.to_f, w.to_f, h.to_f
    raise ArgumentError.new("Invalid control bounds") unless {@x, @y, @w, @h}.all?(&.finite?) && @w > 0 && @h > 0
  end

  def box(kind : String, x : Number, y : Number, w : Number, h : Number, fill = "", radius = 0, border = "", action = "") : Paper
    child = Paper.new(kind, x, y, w, h)
    child.fill, child.radius, child.border, child.action = fill, radius.to_f, border, action
    children << child
    child
  end

  def label(text : String, x : Number, y : Number, w : Number, h : Number, size = 14, tone = "ink", face = "bold", align = "left", icon = "", action = "") : Paper
    label = box("label", x, y, w, h, action: action)
    label.text, label.size, label.tone, label.face, label.align, label.icon = text, size.to_f, tone, face, align, icon
    label
  end

  def line(y : Number, inset = 0) : Paper
    box("separator", inset, y, w - inset*2, 1, "line")
  end

  def button(title : String, action : String, x : Number, y : Number, width : Number, height = 44, icon = "", style = "primary") : Paper
    button = box("button", x, y, width, height, style, 10, style == "primary" ? "buttonLine" : (style == "second" ? "secondLine" : ""), action)
    button.text, button.icon, button.align = title, icon, "center"
    button.tone = case style
                  when "primary" then "terminal"
                  when "danger"  then "white"
                  when "success" then "done"
                  else                "ink"
                  end
    button
  end

  def field(key : String, value : String, y : Number, height = 44, focus = false, kind = "field", placeholder = "") : Paper
    field = box(kind, 0, y, w, height, "field", 10, "fieldLine", key)
    field.text, field.focused, field.icon = value, focus, placeholder
    field
  end

  def segments(titles : Array(String), icons : Array(String), actions : Array(String), selected : Int, y : Number, width : Number, height : Number, weighted = false) : Paper
    raise ArgumentError.new("Missing segment") unless (0...titles.size).includes?(selected) && titles.size == icons.size && actions.size == icons.size
    row = box("segments", 0, y, width, height, "track", 10, "fieldLine")
    left = 4.0
    titles.each_with_index do |title, i|
      span = (width - 8.0) * (weighted ? (i == 1 ? 0.40 : 0.30) : 1.0/titles.size)
      row.box("selection", left, 4, span, height - 8, "selected", 7, "strong") if selected == i
      row.label(title, left, 4, span, height - 8, 13, selected == i ? "link" : "soft", "bold", "center", icons[i], actions[i])
      left += span
    end
    row
  end

  def toggle(key : String, on : Bool, x : Number, y : Number) : Paper
    control = box("switch", x, y, 46, 44, action: key)
    control.box("track", 0, 9, 46, 26, on ? "on" : "off", 13, "strong")
    control.box("knob", on ? 24 : 3, 12, 19, 20, on ? "thumb" : "idleThumb", 10)
    control
  end

  def stepper(value : UInt8, y : Number, height = 46) : Paper
    raise ArgumentError.new("Outside stepper bounds") unless (1..99).includes?(value) && w >= 112
    row = box("stepper", 0, y, w, height, "field", 10, "strong")
    row.label("", 0, 0, 44, height, 14, "soft", "bold", "center", "minus", "group:#{value - 1}")
    row.label(value.to_s, 44, 0, w - 88, height, 14, "ink", "digit", "center")
    row.label("", w - 44, 0, 44, height, 14, "soft", "bold", "center", "plus", "group:#{value + 1}")
    row
  end

  def slider(value : UInt8, y : Number, knob : String) : Paper
    raise ArgumentError.new("Outside slider bounds") unless (1..12).includes?(value) && !knob.empty?
    slider = box("slider", 0, y, w, 44, action: "age")
    progress = (w * (0.14 + (value - 1) * 0.81 / 11)).clamp(13.0, w - 13)
    slider.box("rail", 0, 19, w, 6, "rail", 3, "fieldLine")
    slider.box("fill", 0, 19, progress, 6, "primary", 3)
    slider.box("thumb", progress - 13, 9, 26, 26).icon = knob
    slider
  end
end
