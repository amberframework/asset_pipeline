require "spec"
require "../../src/ui"

{% if flag?(:macos) %}
  # Keep the examples at file scope so the collar checker sees each entry point.
  require "./apple_controls_cases_spec"
{% end %}
