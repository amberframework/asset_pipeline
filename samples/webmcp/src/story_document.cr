require "amber"

# Selects an already retained document after the CSRF pipe has read the body.
module StoryDocument
  MINIMUM_BYTES =  3_u8
  MAXIMUM_BYTES = 64_u8

  enum Source : UInt8
    Refuse
    Parameter
    Request
  end

  # Prefers the parameter. An older request with no parameter has no second copy.
  def self.source(length : UInt8?, has_parameter : Bool, has_document_cache : Bool) : Source
    return Source::Refuse unless length && MINIMUM_BYTES <= length <= MAXIMUM_BYTES
    return Source::Parameter if has_parameter
    has_document_cache ? Source::Request : Source::Refuse
  end

  # Returns a complete document or nil. A shorter _json field stays refused
  # even when a second source could supply an entire document.
  def self.read(request : HTTP::Request, parameter : String?, has_document_cache : Bool) : String?
    length = request.headers["Content-Length"]?.try &.to_u8?
    document = case source(length, !parameter.nil?, has_document_cache)
               in .refuse?    then return
               in .parameter? then parameter
               in .request?   then request.read_document_body
               end
    document if document && document.bytesize == length
  end
end
