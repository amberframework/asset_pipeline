module MountedScreenSpec
  # A view whose rendering fails, as a subtree with a broken native side would.
  class FailsToRender < UI::View
    def accept(visitor : UI::PlatformVisitor) : NoReturn
      raise UI::RenderError.new("FailsToRender cannot render")
    end
  end
end
