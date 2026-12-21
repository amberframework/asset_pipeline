require "../spec_helper"
require "../../../src/components/integration"

# HTML Living Standard §§2.3.2 and 4.12.1. A present defer may use its own name.
describe Components::Integration do
  describe ".reactive_script_tag" do
    it "defers the minified script and initializes it with debug off by default" do
      tag = Components::Integration.reactive_script_tag
      tag.should start_with(%(<script src="/js/amber-reactive.min.js" defer="defer">))
      tag.should contain("debug: false")
    end

    context "at the boundary of development mode" do
      it "defers the full script and keeps debug initialization" do
        tag = Components::Integration.reactive_script_tag(minified: false, debug: true)
        tag.should start_with(%(<script src="/js/amber-reactive.js" defer="defer">))
        tag.should contain("debug: true")
        tag.should contain("reactive.init()")
      end
    end

    context "just past the boundary with automatic initialization disabled" do
      it "emits exactly the external tag on either path" do
        {true, false}.each do |minified|
          tag = Components::Integration.reactive_script_tag(minified: minified, auto_init: false)
          path = minified ? "/js/amber-reactive.min.js" : "/js/amber-reactive.js"
          expected = %(<script src="#{path}" defer="defer"></script>)
          tag.match(/reactive\.init/).should be_nil
          tag.bytesize.should eq(expected.bytesize)
          tag.should eq(expected)
        end
      end
    end
  end
end
