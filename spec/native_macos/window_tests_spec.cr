require "spec"
require "./support/window_tests"

describe WindowTests do
  describe ".may_open?" do
    it "lets windows open only when AP_WINDOW_TESTS is 1" do
      WindowTests.may_open?("1").should be_true
      WindowTests.may_open?(nil).should be_false
      WindowTests.may_open?("").should be_false
      WindowTests.may_open?("0").should be_false
      WindowTests.may_open?("true").should be_false
    end
  end
end
