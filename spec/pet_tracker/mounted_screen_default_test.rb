require "minitest/autorun"
require_relative "../../scripts/check_mounted_screen_default"

class MountedScreenDefaultTest < Minitest::Test
  def test_accepts_retained_mounts_and_explicit_resets
    assert_empty errors("screen = renderer.mount(view)\nscreen.update(next_tree)")
    assert_empty errors("def update\n  @screen ||= renderer.mount(view)\n  @screen.update(tree)\nend")
    assert_empty errors("routes.show(page, view)\nroutes.chrome(bar)")
    assert_empty errors("def reset_scale\n  renderer.full_remount(view)\nend")
    assert_empty errors("UI::App.run { view }\nUI::App.update_view")
    assert_empty errors('UI::Web::Renderer.new.render(view)')
    assert_empty errors(%q{# renderer.render(tree)
      label = "screen.teardown! and renderer.render(tree)"})
  end

  def test_rejects_rebuilding_in_an_update_or_callback
    ['renderer.render(tree)', 'renderer.full_remount(tree)', '@screen = renderer.mount(tree)',
     'UI::MountedScreen.new(renderer, tree)', '@screen.teardown!'].each do |operation|
      refute_empty errors("def change_state\n  #{operation}\nend"), operation
      refute_empty errors("button.on_tap do\n  #{operation}\nend"), operation
    end
  end

  def test_rejects_aliases_and_multiline_calls
    refute_empty errors("r = UI::AppKit::Renderer.new\nr.render view")
    refute_empty errors("UI::UIKit::Renderer.new\n  .render(tree)")
    refute_empty errors("old.teardown!\nnew_screen = other.mount(tree)")
    refute_empty errors("screen = renderer.mount(tree)\nscreen = renderer.mount(next_tree)")
  end

  def test_checks_helpers_without_a_renderer_constructor
    refute_empty errors("def save\n  @renderer\n    .render(tree)\nend")
    refute_empty errors("def commit_action\n  @renderer.render(next_view)\nend")
    refute_empty errors("def update\n  @renderer\n    .mount(next_view)\nend")
    refute_empty errors("def redraw\n  @screen = UI::AppKit::Renderer.new.mount(next_view)\nend")
    assert_empty errors("def new_window\n  @screen = renderer.mount(tree)\nend")
    assert_empty errors("def update\n  component.render(tree)\nend")
  end

  private

  def errors(text)
    MountedScreenDefault.errors(text)
  end
end
