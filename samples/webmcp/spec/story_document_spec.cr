require "spec"
require "../application"
require "./support/story_body"

# The source is a function of three facts. Check every value of the bounded
# length and both possible answers to each availability question.
private def check_story_sources(length : UInt8?) : UInt8
  checked = 0_u8
  {false, true}.each do |has_parameter|
    {false, true}.each do |has_document_cache|
      source = StoryDocument.source(length, has_parameter, has_document_cache)
      if !length || length < 3_u8 || length > 64_u8
        source.refuse?.should be_true, "The story needs a declared length of 3 through 64 bytes"
      elsif has_parameter
        source.parameter?.should be_true, "A supplied parameter is checked before any other source"
      elsif has_document_cache
        source.request?.should be_true, "An empty field list can use Amber's retained document"
      else
        source.refuse?.should be_true, "The earlier reader never touches the exhausted stream"
      end
      checked += 1_u8
    end
  end
  checked
end

# Supply distinct bytes to the two readers even when both lengths match.
# The stream represents the bytes available to Amber's document reader.
private def check_story_reads(length : UInt8?) : UInt8
  checked = 0_u8
  width = (length || 3_u8).to_u16
  shorter = width > 0_u16 ? width - 1_u16 : 0_u16
  longer = width + 1_u16
  {nil, "", "{}", " " * shorter, "{ }".ljust(width), "{ }".ljust(longer), %({"a":"€"})}.each do |parameter|
    {nil, "", "{}", "\t" * shorter, "{\t}".ljust(width), "{\t}".ljust(longer), %({"b":"é"})}.each do |cached|
      check_story_read(length, parameter, cached)
      checked += 1_u8
    end
  end
  checked
end

private def check_story_read(length : UInt8?, parameter : String?, cached : String?) : Nil
  body = StoryBody.new(cached || "unused")
  request = HTTP::Request.new("POST", "/", HTTP::Headers{"Content-Type" => "application/json"}, body)
  if length
    request.headers["Content-Length"] = length.to_s
  else
    request.headers.delete("Content-Length")
  end

  body.exhausted?.should be_false
  body.pos.should eq(0)
  source = StoryDocument.source(length, !parameter.nil?, !cached.nil?)
  if source.request? && cached && cached.bytesize == 65
    expect_raises(Amber::Exceptions::ParameterLimitExceeded, "Request parameters exceed the max_document_body_bytes limit of 64.") do
      StoryDocument.read(request, parameter, true)
    end
    body.pos.should eq(65)
    body.exhausted?.should be_false
    return
  end

  actual = StoryDocument.read(request, parameter, !cached.nil?)
  expected = parameter || cached
  if source.refuse? || !expected || expected.bytesize != length
    actual.should be_nil, "Every selected document must match the declared byte count exactly"
  else
    actual.should eq(expected), "The selected source supplies every byte of the story"
  end
  body.exhausted?.should eq(source.request?), "Only a selected request document is read"
  body.pos.should eq(source.request? && cached ? cached.bytesize : 0)
end

describe StoryDocument do
  describe ".source" do
    it "checks all 1,028 source choices" do
      checked = check_story_sources(nil).to_u16
      (UInt8::MIN..UInt8::MAX).each { |length| checked += check_story_sources(length) }
      checked.should eq(1_028_u16)
    end

    context "at the boundary of a permitted document" do
      it "uses either source at the exact limits" do
        StoryDocument.source(3_u8, false, true).request?.should be_true
        StoryDocument.source(64_u8, true, false).parameter?.should be_true
      end
    end

    context "just past the boundary of a permitted document" do
      it "refuses short, oversized and absent lengths" do
        {2_u8, 65_u8, nil}.each do |length|
          StoryDocument.source(length, true, true).should eq(StoryDocument::Source::Refuse)
          StoryDocument.source(length, false, true).request?.should be_false
        end
      end
    end
  end

  describe ".read" do
    it "checks 12,593 combinations against the actual document reader" do
      checked = check_story_reads(nil).to_u16
      (UInt8::MIN..UInt8::MAX).each { |length| checked += check_story_reads(length) }
      checked.should eq(12_593_u16)
    end

    context "at the boundary of the header's storage type" do
      it "refuses 255 bytes before accessing the body" do
        check_story_reads(UInt8::MAX).should eq(49_u8)
      end
    end

    context "just past the boundary of the header's storage type" do
      it "refuses 256 and malformed lengths before accessing the body" do
        {"256", "18446744073709551616", "-1", "+3", " 3 ", " 3", "3 ", "3\t", "3x", "3,3", "３", ""}.each do |header|
          body = StoryBody.new("{ }")
          request = HTTP::Request.new("POST", "/", HTTP::Headers.new, body)
          request.headers["Content-Length"] = header
          StoryDocument.read(request, "{ }", true).should be_nil, "A length field contains only decimal digits and fits one byte"
          StoryDocument.read(request, nil, true).should be_nil, "An invalid length refuses the read before touching the story"
          body.exhausted?.should be_false
          body.pos.should eq(0)
        end
      end

      it "refuses a newline while constructing the header" do
        body = StoryBody.new("{ }")
        request = HTTP::Request.new("POST", "/", HTTP::Headers.new, body)
        expect_raises(ArgumentError, "Header content contains invalid character '\\n'") do
          request.headers["Content-Length"] = "3\n"
        end
        body.exhausted?.should be_false
        body.pos.should eq(0)
      end
    end

    it "uses a decimal length with leading zeros and counts UTF-8 bytes from either source" do
      document = %({"a":"€"})
      document.bytesize.should eq(11)
      document.size.should eq(9)
      {nil, document}.each do |parameter|
        body = StoryBody.new(document)
        request = HTTP::Request.new("POST", "/", HTTP::Headers.new, body)
        request.headers["Content-Length"] = "009"
        StoryDocument.read(request, parameter, true).should be_nil
        body.exhausted?.should eq(parameter.nil?)
        body.pos.should eq(parameter ? 0 : 11)

        body = StoryBody.new(document)
        request = HTTP::Request.new("POST", "/", HTTP::Headers.new, body)
        request.headers["Content-Length"] = "011"
        StoryDocument.read(request, parameter, true).should eq(document)
        body.exhausted?.should eq(parameter.nil?)
        body.pos.should eq(parameter ? 0 : 11)
      end
    end

    it "requires a single declared length before selecting a source" do
      {"3", "4"}.each do |second|
        body = StoryBody.new("{ }")
        request = HTTP::Request.new("POST", "/", HTTP::Headers.new, body)
        request.headers["Content-Length"] = "3"
        request.headers.add("Content-Length", second)
        StoryDocument.read(request, "{ }", true).should be_nil
        StoryDocument.read(request, nil, true).should be_nil
        body.exhausted?.should be_false
        body.pos.should eq(0)
      end
    end
  end
end
