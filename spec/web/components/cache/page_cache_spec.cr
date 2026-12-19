require "../../spec_helper"
require "log/spec"
require "compress/gzip"
require "../../../../src/components/cache/page_cache"
require "../../../../src/components/cache/page_cache_handler"
require "../../../../src/components/cache/configuration"

# Amber reopens the context with this property; the handler reads it when present.
class HTTP::Server::Context
  property content : String?
end

private PAGE_HTML = "<html>#{"page body " * 40}</html>"

private def new_cache(settings = Components::Cache::PageCache::Settings.new) : Components::Cache::PageCache
  Components::Cache::PageCache.new(Components::Cache::MemoryCacheStore.new(1_048_576_i64), settings)
end

private def context_for(path : String = "/", headers : HTTP::Headers = HTTP::Headers.new, method : String = "GET") : {HTTP::Server::Context, IO::Memory}
  output = IO::Memory.new
  request = HTTP::Request.new(method, path, headers)
  {HTTP::Server::Context.new(request, HTTP::Server::Response.new(output)), output}
end

# Sends one request through the page cache and returns the parsed response.
private def answer(cache, page_key : String, accept_encoding : String? = nil, if_none_match : String? = nil, method : String = "GET", &block : Components::Cache::PageCache::PageBuild -> String) : HTTP::Client::Response
  headers = HTTP::Headers.new
  headers["Accept-Encoding"] = accept_encoding if accept_encoding
  headers["If-None-Match"] = if_none_match if if_none_match
  context, output = context_for(headers: headers, method: method)
  cache.answer(context, page_key) { |build| block.call(build) }
  context.response.close
  output.rewind
  HTTP::Client::Response.from_io(output, ignore_body: method == "HEAD", decompress: false)
end

private def answer(cache, page_key : String, accept_encoding : String? = nil, if_none_match : String? = nil, method : String = "GET") : HTTP::Client::Response
  answer(cache, page_key, accept_encoding, if_none_match, method) { |_build| PAGE_HTML }
end

private def gunzip(body : String) : String
  Compress::Gzip::Reader.open(IO::Memory.new(body)) { |gzip| gzip.gets_to_end }
end

# Serves the page twice, so the third request sees compressed bytes and ETags.
private def warmed_cache : Components::Cache::PageCache
  cache = new_cache
  2.times { answer(cache, "pet:1") }
  cache
end

private def etag_for(cache, accept_encoding : String? = nil) : String
  answer(cache, "pet:1", accept_encoding).headers["ETag"]
end

# Sends one GET through the page cache with *headers* and returns the parsed response.
private def answer_with_headers(cache, page_key : String, headers : HTTP::Headers) : HTTP::Client::Response
  context, output = context_for(headers: headers)
  cache.answer(context, page_key) { |_build| PAGE_HTML }
  context.response.close
  output.rewind
  HTTP::Client::Response.from_io(output, decompress: false)
end

describe Components::Cache::PageCache do
  describe "the BREACH guard" do
    it "serves the stored gzip copy to same-origin requests and top-level cross-site page loads" do
      cache = warmed_cache
      {
        HTTP::Headers{"Accept-Encoding" => "gzip", "Sec-Fetch-Site" => "same-origin", "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document"},
        HTTP::Headers{"Accept-Encoding" => "gzip", "Sec-Fetch-Site" => "cross-site", "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document"},
        HTTP::Headers{"Accept-Encoding" => "gzip", "Host" => "example.com", "Referer" => "https://example.com/posts"},
      }.each do |headers|
        response = answer_with_headers(cache, "pet:1", headers)
        response.headers["Content-Encoding"].should eq("gzip")
        response.headers["Vary"].should eq(Components::Cache::BreachGuard::VARY_FIELDS)
        gunzip(response.body).should eq(PAGE_HTML)
      end
    end

    it "serves the uncompressed copy to cross-site subresources and foreign Referers" do
      cache = warmed_cache
      identity_etag = etag_for(cache)
      {
        HTTP::Headers{"Accept-Encoding" => "gzip", "Sec-Fetch-Site" => "cross-site", "Sec-Fetch-Mode" => "no-cors", "Sec-Fetch-Dest" => "image"},
        HTTP::Headers{"Accept-Encoding" => "gzip", "Sec-Fetch-Site" => "cross-site", "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "iframe"},
        HTTP::Headers{"Accept-Encoding" => "gzip,deflate,compress,br", "Host" => "example.com", "Referer" => "https://google.com/"},
      }.each do |headers|
        response = answer_with_headers(cache, "pet:1", headers)
        response.headers["Content-Encoding"]?.should be_nil
        response.headers["ETag"].should eq(identity_etag)
        response.headers["Vary"].should eq(Components::Cache::BreachGuard::VARY_FIELDS)
        response.body.should eq(PAGE_HTML)
      end
    end
  end

  describe "the second-request compression policy" do
    it "sends the first request plain, with no ETag" do
      cache = new_cache
      response = answer(cache, "pet:1", "gzip")
      response.status_code.should eq(200)
      response.headers["Content-Encoding"]?.should be_nil
      response.headers["ETag"]?.should be_nil
      response.body.should eq(PAGE_HTML)
      cache.upgrade_count.should eq(0)
      cache.miss_count.should eq(1)
    end

    it "compresses and hashes on the second request, once" do
      cache = new_cache
      answer(cache, "pet:1", "gzip")
      second = answer(cache, "pet:1", "gzip") { |_build| raise "the page must not rebuild" }
      second.headers["Content-Encoding"].should eq("gzip")
      second.headers["ETag"]?.should_not be_nil
      gunzip(second.body).should eq(PAGE_HTML)
      cache.upgrade_count.should eq(1)
      answer(cache, "pet:1", "gzip")
      cache.upgrade_count.should eq(1)
      cache.hit_count.should eq(2)
    end

    it "charges the budget for the compressed bytes the upgrade adds" do
      store = Components::Cache::MemoryCacheStore.new(1_048_576_i64)
      cache = Components::Cache::PageCache.new(store)
      answer(cache, "pet:1")
      before_upgrade = store.stored_bytes
      answer(cache, "pet:1")
      store.stored_bytes.should be > before_upgrade
    end

    it "serves identity from the same page to a client without gzip" do
      cache = warmed_cache
      response = answer(cache, "pet:1")
      response.headers["Content-Encoding"]?.should be_nil
      response.body.should eq(PAGE_HTML)
    end
  end

  describe "response headers" do
    it "sends Vary and no-cache on every answer" do
      cache = new_cache
      first = answer(cache, "pet:1")
      first.headers["Vary"].should eq(Components::Cache::BreachGuard::VARY_FIELDS)
      first.headers["Cache-Control"].should eq("no-cache")
      second = answer(cache, "pet:1", "gzip")
      second.headers["Vary"].should eq(Components::Cache::BreachGuard::VARY_FIELDS)
      second.headers["Cache-Control"].should eq("no-cache")
    end

    it "sends a body-less HEAD with the page's length" do
      cache = warmed_cache
      response = answer(cache, "pet:1", method: "HEAD")
      response.status_code.should eq(200)
      response.headers["Content-Length"].should eq(PAGE_HTML.bytesize.to_s)
    end

    it "keeps gzip of the same input stable" do
      Components::Cache::StoredPage.gzip(PAGE_HTML.to_slice).should eq(Components::Cache::StoredPage.gzip(PAGE_HTML.to_slice))
    end
  end

  describe "ETag handling" do
    it "gives each representation its own strong ETag" do
      cache = warmed_cache
      identity = etag_for(cache)
      gzip = etag_for(cache, "gzip")
      identity.should_not eq(gzip)
      identity.should start_with('"')
      identity.should_not start_with("W/")
    end

    it "answers 304 with an empty body for a matching ETag" do
      cache = warmed_cache
      etag = etag_for(cache)
      response = answer(cache, "pet:1", if_none_match: etag)
      response.status_code.should eq(304)
      response.body.should eq("")
      response.headers["ETag"].should eq(etag)
      response.headers["Content-Encoding"]?.should be_nil
    end

    it "matches a value inside a list" do
      cache = warmed_cache
      answer(cache, "pet:1", if_none_match: %("other", #{etag_for(cache)}, "more")).status_code.should eq(304)
    end

    it "matches the weak form" do
      cache = warmed_cache
      answer(cache, "pet:1", if_none_match: "W/#{etag_for(cache)}").status_code.should eq(304)
    end

    it "matches the star form" do
      cache = warmed_cache
      answer(cache, "pet:1", if_none_match: "*").status_code.should eq(304)
    end

    it "does not match an unrelated value or another representation's ETag" do
      cache = warmed_cache
      answer(cache, "pet:1", if_none_match: %("other")).status_code.should eq(200)
      answer(cache, "pet:1", "gzip", if_none_match: etag_for(cache)).status_code.should eq(200)
    end

    it "never answers 304 to the star form for a page with no ETag" do
      cache = new_cache
      answer(cache, "pet:1", if_none_match: "*").status_code.should eq(200)
    end
  end

  describe "Accept-Encoding" do
    it "honors a q of zero and a list in any case" do
      cache = warmed_cache
      answer(cache, "pet:1", "gzip;q=0").headers["Content-Encoding"]?.should be_nil
      answer(cache, "pet:1", "deflate, GZip").headers["Content-Encoding"].should eq("gzip")
    end
  end

  describe "settings" do
    it "stores no gzip when gzip is off" do
      settings = Components::Cache::PageCache::Settings.new
      settings.stores_gzip = false
      cache = new_cache(settings)
      2.times { answer(cache, "pet:1", "gzip") }
      response = answer(cache, "pet:1", "gzip")
      response.headers["Content-Encoding"]?.should be_nil
      response.headers["ETag"]?.should_not be_nil
    end

    it "sends no ETag when ETags are off" do
      settings = Components::Cache::PageCache::Settings.new
      settings.sends_etag = false
      cache = new_cache(settings)
      2.times { answer(cache, "pet:1") }
      answer(cache, "pet:1").headers["ETag"]?.should be_nil
    end

    it "stores Brotli by default and prefers it over gzip" do
      cache = warmed_cache
      response = answer(cache, "pet:1", "gzip, br")
      response.headers["Content-Encoding"].should eq("br")
      String.new(::Mica::Brotli.decode(response.body.to_slice, limits: ::Mica::Brotli::DecodeLimits::TRUSTED_ASSET, timeout: nil)).should eq(PAGE_HTML)
    end

    it "answers gzip when Brotli is turned off" do
      settings = Components::Cache::PageCache::Settings.new
      settings.stores_brotli = false
      cache = new_cache(settings)
      2.times { answer(cache, "pet:1") }
      answer(cache, "pet:1", "gzip, br").headers["Content-Encoding"].should eq("gzip")
    end
  end

  describe "the stale-write guard" do
    it "does not store a page a newer write cleared while it was rendering" do
      cache = new_cache
      answer(cache, "pet:1") do |_build|
        cache.clear_page("pet:1")
        "stale render"
      end.body.should eq("stale render")
      answer(cache, "pet:1") { |_build| "fresh render" }.body.should eq("fresh render")
    end
  end

  describe "fragments for cleared pages" do
    it "stores no fragments for a page no write has cleared" do
      store = Components::Cache::MemoryCacheStore.new(1_048_576_i64)
      cache = Components::Cache::PageCache.new(store)
      answer(cache, "pet:1") do |build|
        build.stores_fragments?.should be_false
        build.fragment("row:1") { "row" }
      end
      store.exists?("row:1").should be_false
      cache.fragment_build_count.should eq(0)
    end

    it "stores fragments on the first build after a write clears the page" do
      store = Components::Cache::MemoryCacheStore.new(1_048_576_i64)
      cache = Components::Cache::PageCache.new(store)
      answer(cache, "pet:1")
      cache.clear_page("pet:1")
      answer(cache, "pet:1") { |build| build.fragment("row:1") { "row" } }.body.should eq("row")
      store.exists?("row:1").should be_true
      cache.fragment_build_count.should eq(1)
    end

    it "does not mark a page a write did not actually remove" do
      store = Components::Cache::MemoryCacheStore.new(1_048_576_i64)
      cache = Components::Cache::PageCache.new(store)
      cache.clear_page("never_stored")
      answer(cache, "never_stored") do |build|
        build.stores_fragments?.should be_false
        "page"
      end
    end

    it "stores no fragments when turned off" do
      settings = Components::Cache::PageCache::Settings.new
      settings.stores_fragments_after_write = false
      cache = new_cache(settings)
      answer(cache, "pet:1")
      cache.clear_page("pet:1")
      answer(cache, "pet:1") do |build|
        build.stores_fragments?.should be_false
        "page"
      end
    end

    it "marks numbered pages it clears" do
      cache = new_cache
      answer(cache, "pet_index:2")
      cache.clear_pages_numbered_from("pet_index:", 1)
      answer(cache, "pet_index:2") do |build|
        build.stores_fragments?.should be_true
        "page"
      end
    end

    it "clears fragments a write made wrong" do
      store = Components::Cache::MemoryCacheStore.new(1_048_576_i64)
      cache = Components::Cache::PageCache.new(store)
      store.write("row:1", "row")
      cache.clear_fragments(["row:1"])
      store.exists?("row:1").should be_false
    end
  end

  describe "#rebuild_after_write" do
    it "does nothing by default" do
      cache = new_cache
      cache.clear_page("pet:1")
      cache.rebuild_after_write("pet:1") { |_build| raise "must not build" }
      cache.rebuild_count.should eq(0)
    end

    it "rebuilds when turned on, so the next request is a hit" do
      settings = Components::Cache::PageCache::Settings.new
      settings.rebuilds_after_write = true
      cache = new_cache(settings)
      cache.rebuild_after_write("pet:1") { |_build| PAGE_HTML }
      cache.rebuild_count.should eq(1)
      answer(cache, "pet:1") { |_build| raise "must not rebuild" }.body.should eq(PAGE_HTML)
    end

    it "logs a failed rebuild, because the write has already committed" do
      settings = Components::Cache::PageCache::Settings.new
      settings.rebuilds_after_write = true
      cache = new_cache(settings)
      Log.capture("asset_pipeline.page_cache") do |logs|
        cache.rebuild_after_write("pet:1") { |_build| raise "database gone" }
        logs.check(:warn, /could not rebuild pet:1/)
      end
    end
  end

  describe "configuration" do
    it "shares the configured store and settings" do
      store = Components::Cache::MemoryCacheStore.new(4096_i64)
      Components::Cache.configure do |config|
        config.use_custom_cache(store)
        config.page_cache.rebuilds_after_write = true
      end
      Components::Cache.page_cache.store.should be(store)
      Components::Cache.page_cache.settings.rebuilds_after_write?.should be_true
      Components::Cache.configure do |config|
        config.use_memory_cache
        config.page_cache.rebuilds_after_write = false
      end
    end
  end
end

private def run_handler(handler : Components::Cache::PageCacheHandler, path : String = "/page", headers = HTTP::Headers.new, &downstream : HTTP::Server::Context ->) : HTTP::Client::Response
  context, output = context_for(path, headers)
  handler.next = downstream
  handler.call(context)
  context.response.close
  output.rewind
  HTTP::Client::Response.from_io(output, decompress: false)
end

describe Components::Cache::PageCacheHandler do
  it "stores a captured response and answers the next request from memory" do
    cache = new_cache
    handler = Components::Cache::PageCacheHandler.new(cache) { |context| context.request.path }
    downstream_calls = 0
    response = run_handler(handler) do |context|
      downstream_calls += 1
      context.response.content_type = "text/html"
      context.response.print PAGE_HTML
    end
    response.body.should eq(PAGE_HTML)
    response.headers["Cache-Control"].should eq("no-cache")

    second = run_handler(handler) { |_context| raise "must not reach the application" }
    second.body.should eq(PAGE_HTML)
    downstream_calls.should eq(1)
  end

  it "reads Amber's context content when the body is not written yet" do
    cache = new_cache
    handler = Components::Cache::PageCacheHandler.new(cache) { |context| context.request.path }
    run_handler(handler) { |context| context.content = PAGE_HTML }
    second = run_handler(handler) { |_context| raise "must not reach the application" }
    second.body.should eq(PAGE_HTML)
  end

  it "leaves a request alone when the block names no page" do
    handler = Components::Cache::PageCacheHandler.new(new_cache) { |_context| nil }
    calls = 0
    2.times { run_handler(handler) { |_context| calls += 1 } }
    calls.should eq(2)
  end

  it "does not store a response that sets a cookie" do
    cache = new_cache
    handler = Components::Cache::PageCacheHandler.new(cache) { |context| context.request.path }
    calls = 0
    2.times do
      run_handler(handler) do |context|
        calls += 1
        context.response.headers["Set-Cookie"] = "a=1"
        context.response.print PAGE_HTML
      end
    end
    calls.should eq(2)
  end

  it "does not store an empty response" do
    cache = new_cache
    handler = Components::Cache::PageCacheHandler.new(cache) { |context| context.request.path }
    calls = 0
    2.times { run_handler(handler) { |_context| calls += 1 } }
    calls.should eq(2)
  end

  it "does not store a failed response" do
    cache = new_cache
    handler = Components::Cache::PageCacheHandler.new(cache) { |context| context.request.path }
    calls = 0
    2.times do
      run_handler(handler) do |context|
        calls += 1
        context.response.status_code = 500
        context.response.print "oops"
      end
    end
    calls.should eq(2)
  end

  it "does not store a page a write cleared while it was rendering" do
    cache = new_cache
    handler = Components::Cache::PageCacheHandler.new(cache) { |context| context.request.path }
    run_handler(handler) do |context|
      cache.clear_page("/page")
      context.response.print "stale"
    end
    second = run_handler(handler) { |context| context.response.print "fresh" }
    second.body.should eq("fresh")
  end

  it "passes through when an upstream handler already compresses" do
    cache = new_cache
    handler = Components::Cache::PageCacheHandler.new(cache) { |context| context.request.path }
    context, _output = context_for("/page")
    context.response.headers["Content-Encoding"] = "gzip"
    calls = 0
    handler.next = ->(_context : HTTP::Server::Context) { calls += 1; nil }
    handler.call(context)
    calls.should eq(1)
    cache.miss_count.should eq(0)
  end
end

private def page_cache_with_marked_pages(page_count : UInt16) : Components::Cache::PageCache
  store = Components::Cache::MemoryCacheStore.new(16_777_216_i64)
  cache = Components::Cache::PageCache.new(store)
  list_of_page_keys = Array(String).new(page_count) { |index| "p#{index}" }
  list_of_page_keys.each { |page_key| store.write_bytes("#{Components::Cache::PageCache::KEY_PREFIX}#{page_key}", "x".to_slice) }
  cache.clear_pages(list_of_page_keys)
  cache
end

private def stores_fragments_on_next_build?(cache : Components::Cache::PageCache, page_key : String) : Bool
  stores_fragments = false
  cache.build_and_store(page_key) do |build|
    stores_fragments = build.stores_fragments?
    "page"
  end
  stores_fragments
end

describe Components::Cache::PageCache do
  describe "CLEARED_MARK_LIMIT" do
    it "is 8192 cleared pages" do
      Components::Cache::PageCache::CLEARED_MARK_LIMIT.should eq(8192)
    end

    context "at the boundary: 8192 cleared pages" do
      it "keeps the oldest mark when 8192 pages are cleared" do
        cache = page_cache_with_marked_pages(Components::Cache::PageCache::CLEARED_MARK_LIMIT.to_u16)
        stores_fragments_on_next_build?(cache, "p0").should be_true
      end
    end

    context "just past the boundary: 8193 cleared pages" do
      it "drops the oldest mark and keeps the newest when 8193 pages are cleared" do
        cache = page_cache_with_marked_pages((Components::Cache::PageCache::CLEARED_MARK_LIMIT + 1).to_u16)
        stores_fragments_on_next_build?(cache, "p0").should be_false
        stores_fragments_on_next_build?(cache, "p#{Components::Cache::PageCache::CLEARED_MARK_LIMIT}").should be_true
      end
    end
  end
end

# A StoredPage payload: the format marker, the derived flag, seven little-endian field sizes,
# then *payload_size* bytes.
private def stored_page_payload(list_of_field_sizes : Array(UInt32), payload_size : UInt16, marker : UInt8 = Components::Cache::StoredPage::FORMAT_MARKER) : Bytes
  encoded = Bytes.new(Components::Cache::StoredPage::HEADER_BYTES + payload_size)
  encoded[0] = marker
  list_of_field_sizes.each_with_index do |field_size, field_index|
    IO::ByteFormat::LittleEndian.encode(field_size, encoded[2 + field_index * 4, 4])
  end
  encoded
end

private NO_FIELDS = Array(UInt32).new(Components::Cache::StoredPage::FIELD_COUNT, 0_u32)

describe Components::Cache::StoredPage do
  describe ".from_bytes" do
    it "reads back a page written by #to_bytes" do
      encoded = Components::Cache::StoredPage.plain("<p>x</p>", "text/html").to_bytes
      page = Components::Cache::StoredPage.from_bytes(encoded)
      page.should_not be_nil
      if page
        page.content_type.should eq("text/html")
        String.new(page.html).should eq("<p>x</p>")
      end
    end

    context "at the boundary: a payload of exactly the header" do
      it "reads a payload of exactly the header with every field empty" do
        page = Components::Cache::StoredPage.from_bytes(stored_page_payload(NO_FIELDS, 0_u16))
        page.should_not be_nil
        page.try(&.html.empty?).should be_true
      end
    end

    context "just past the boundary: a payload one byte shorter than the header" do
      it "returns nil for a payload one byte shorter than the header" do
        Components::Cache::StoredPage.from_bytes(Bytes.new(Components::Cache::StoredPage::HEADER_BYTES - 1, Components::Cache::StoredPage::FORMAT_MARKER)).should be_nil
      end
    end

    context "just past the boundary: an empty payload" do
      it "returns nil for an empty payload" do
        Components::Cache::StoredPage.from_bytes(Bytes.empty).should be_nil
      end
    end

    context "just past the boundary: the format marker one step either side" do
      it "returns nil for a payload whose marker is one below the format marker" do
        Components::Cache::StoredPage.from_bytes(stored_page_payload(NO_FIELDS, 0_u16, marker: 0xA6_u8)).should be_nil
      end

      it "returns nil for a payload whose marker is one above the format marker" do
        Components::Cache::StoredPage.from_bytes(stored_page_payload(NO_FIELDS, 0_u16, marker: 0xA8_u8)).should be_nil
      end
    end

    context "at the boundary: declared field sizes that sum to the payload after the header" do
      it "reads a payload whose fields sum to exactly its length after the header" do
        sizes = NO_FIELDS.dup
        sizes[1] = 5_u32
        Components::Cache::StoredPage.from_bytes(stored_page_payload(sizes, 5_u16)).try(&.html.size).should eq(5)
      end
    end

    context "just past the boundary: declared field sizes one byte off the payload after the header" do
      it "returns nil when the fields sum to one byte more or one byte less than its length after the header" do
        sizes = NO_FIELDS.dup
        sizes[1] = 5_u32
        Components::Cache::StoredPage.from_bytes(stored_page_payload(sizes, 4_u16)).should be_nil
        Components::Cache::StoredPage.from_bytes(stored_page_payload(sizes, 6_u16)).should be_nil
      end
    end

    context "just past the boundary: field sizes past Int32::MAX" do
      it "returns nil for a field size of UInt32::MAX" do
        sizes = NO_FIELDS.dup
        sizes[1] = UInt32::MAX
        Components::Cache::StoredPage.from_bytes(stored_page_payload(sizes, 0_u16)).should be_nil
      end

      it "returns nil for a field size one past Int32::MAX" do
        sizes = NO_FIELDS.dup
        sizes[1] = Int32::MAX.to_u32 + 1_u32
        Components::Cache::StoredPage.from_bytes(stored_page_payload(sizes, 0_u16)).should be_nil
      end

      it "returns nil when the field sizes sum past Int32::MAX" do
        sizes = Array(UInt32).new(Components::Cache::StoredPage::FIELD_COUNT, Int32::MAX.to_u32)
        Components::Cache::StoredPage.from_bytes(stored_page_payload(sizes, 0_u16)).should be_nil
      end
    end
  end

  describe "PageCache#read_stored_page with an oversize stored payload" do
    it "counts a stored payload with a UInt32::MAX field size as a miss" do
      store = Components::Cache::MemoryCacheStore.new(16_777_216_i64)
      cache = Components::Cache::PageCache.new(store)
      sizes = NO_FIELDS.dup
      sizes[1] = UInt32::MAX
      store.write_bytes("#{Components::Cache::PageCache::KEY_PREFIX}oversize", stored_page_payload(sizes, 0_u16))
      cache.read_stored_page("oversize").should be_nil
      cache.miss_count.should eq(1_i64)
    end
  end
end
