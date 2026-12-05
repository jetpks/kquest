# frozen_string_literal: true

require_relative "../test_helper"
require "rack/mock"
require "rack/multipart"
require "stringio"
require "json"
require "omniauth"

# Test helper uses hanami/prepare (not hanami/boot), so providers don't auto-start.
# Start :inertia so shared_props (flash, current_user) are configured before tests,
# and :redis so the SSE transport's Deps["redis"] clients hit the suite's flushed
# database from the first request.
Kquest::App.start(:inertia)
Kquest::App.start(:redis)

module ActionTestHelper
  def app = Kquest::App

  def get(path, params: {})
    query = params.empty? ? "" : URI.encode_www_form(params)
    path_with_query = params.empty? ? path : "#{path}?#{query}"
    env = Rack::MockRequest.env_for(path_with_query, "REQUEST_METHOD" => "GET")
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    app.call(env)
  end

  # GET with X-Inertia + X-Inertia-Version headers for hermetic render tests.
  # The version matches ViteRuby#digest (hashes app/frontend sources, no manifest).
  # Accepts an optional cookie: override so flash round-trips can supply the
  # redirect's set-cookie rather than @session_cookie.
  def inertia_get(path, params: {}, cookie: nil)
    vite_version = Kquest::App["vite"].digest
    query = params.empty? ? "" : URI.encode_www_form(params)
    path_with_query = params.empty? ? path : "#{path}?#{query}"
    env = Rack::MockRequest.env_for(path_with_query, "REQUEST_METHOD" => "GET")
    env["HTTP_X_INERTIA"] = "true"
    env["HTTP_X_INERTIA_VERSION"] = vite_version
    effective_cookie = cookie || @session_cookie
    env["HTTP_COOKIE"] = effective_cookie if effective_cookie
    app.call(env)
  end

  def post(path, params: {})
    body = URI.encode_www_form(flatten_params(params))
    env = Rack::MockRequest.env_for(
      path,
      "REQUEST_METHOD" => "POST",
      "CONTENT_TYPE" => "application/x-www-form-urlencoded",
      input: body
    )
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    app.call(env)
  end

  def patch(path, params: {})
    body = URI.encode_www_form(flatten_params(params))
    env = Rack::MockRequest.env_for(
      path,
      "REQUEST_METHOD" => "PATCH",
      "CONTENT_TYPE" => "application/x-www-form-urlencoded",
      input: body
    )
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    app.call(env)
  end

  # PATCH with X-Inertia so the middleware coerces 302→303 (COERCIBLE_METHODS).
  def inertia_patch(path, params: {})
    body = URI.encode_www_form(flatten_params(params))
    env = Rack::MockRequest.env_for(
      path,
      "REQUEST_METHOD" => "PATCH",
      "CONTENT_TYPE" => "application/x-www-form-urlencoded",
      input: body
    )
    env["HTTP_X_INERTIA"] = "true"
    env["HTTP_X_INERTIA_VERSION"] = Kquest::App["vite"].digest
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    app.call(env)
  end

  def post_raw(path, body:, content_type: "application/x-ndjson")
    env = Rack::MockRequest.env_for(
      path,
      "REQUEST_METHOD" => "POST",
      "CONTENT_TYPE" => content_type,
      "CONTENT_LENGTH" => body.bytesize.to_s,
      input: body
    )
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    app.call(env)
  end

  # POST one file part as multipart/form-data. Rack::Multipart.build_multipart
  # returns the BODY ONLY with a FIXED boundary, so the content-type (and the
  # length it implies) must be set by hand — the request then parses `file` into
  # the symbol-keyed Hash the upload actions guard on ({filename:, type:, name:,
  # tempfile:, head:}).
  def post_multipart(path, file:)
    uploaded = Rack::Multipart::UploadedFile.new(
      nil, file.fetch(:content_type, "text/plain"), false,
      filename: file[:filename], io: StringIO.new(file[:content])
    )
    body = Rack::Multipart.build_multipart({"file" => uploaded})
    env = Rack::MockRequest.env_for(
      path,
      "REQUEST_METHOD" => "POST",
      "CONTENT_TYPE" => "multipart/form-data; boundary=#{Rack::Multipart::MULTIPART_BOUNDARY}",
      "CONTENT_LENGTH" => body.bytesize.to_s,
      input: body
    )
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    app.call(env)
  end

  def delete(path)
    env = Rack::MockRequest.env_for(path, "REQUEST_METHOD" => "DELETE")
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    app.call(env)
  end

  # DELETE with X-Inertia so the middleware coerces 302→303.
  def inertia_delete(path)
    env = Rack::MockRequest.env_for(path, "REQUEST_METHOD" => "DELETE")
    env["HTTP_X_INERTIA"] = "true"
    env["HTTP_X_INERTIA_VERSION"] = Kquest::App["vite"].digest
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    app.call(env)
  end

  def parse_json(body_parts)
    body_str = body_parts.respond_to?(:join) ? body_parts.join : body_parts.to_s
    JSON.parse(body_str)
  end

  def setup_db
    conn = Kquest::App["db.gateway"].connection
    Faker::Internet.unique.clear
    Faker::Number.unique.clear
    [:users].each { |t| conn[t].delete }
  end

  # Establish a signed-in session via the real OmniAuth callback stack.
  def sign_in(user)
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:github] = OmniAuth::AuthHash.new(
      provider: "github",
      uid: user.github_uid,
      info: {
        nickname: user.username,
        name:     user.name.to_s.empty? ? user.username : user.name,
        email:    user.email.to_s.empty? ? "#{user.github_uid}@test.example" : user.email,
        image:    user.avatar_url
      },
      credentials: nil
    )
    _, headers, _ = post("/auth/github/callback")
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    @session_cookie = headers["set-cookie"]&.split(";")&.first
  end

  def sign_out
    @session_cookie = nil
  end

  # Capture flash from a redirect response by following up with an inertia_get("/").
  # Returns the props.flash hash from the next page object.
  # Pass `cookie:` to use an explicit cookie (e.g. from a redirect response's set-cookie
  # while @session_cookie is from a different session state).
  def flash_from_redirect(redirect_headers, path: "/", cookie: nil)
    redirect_cookie = redirect_headers["set-cookie"]&.split(";")&.first
    effective_cookie = cookie || redirect_cookie
    return {} unless effective_cookie
    _, _, body = inertia_get(path, cookie: effective_cookie)
    # Flash lives at props.flash in the Inertia page object, not at the top level.
    parse_json(body).dig("props", "flash") || {}
  end

  def get_stream(path, extra_env: {})
    env = Rack::MockRequest.env_for(path, "REQUEST_METHOD" => "GET")
    env["HTTP_COOKIE"] = @session_cookie if @session_cookie
    env.merge!(extra_env)
    app.call(env)
  end

  # Drives an SSE body (the proc |stream| a stream action returns) and
  # returns the frames it wrote. `stop_when:` is a SENTINEL over the chunks
  # written so far: the body stops the moment it holds — the asserted events
  # are present — so a test pays microseconds for its events, never the
  # window. `timeout:` is the UPPER BOUND only: a body that never satisfies
  # the sentinel is stopped at the bound and the test's own assertions fail
  # on what was collected (a timeout is never a pass).
  def collect_sse_chunks(body, timeout: 5, stop_when: nil)
    chunks = []
    mock_stream = MockStream.new(chunks, stop_when: stop_when)
    Sync do |task|
      task.with_timeout(timeout) do
        body.call(mock_stream)
      end
    rescue Async::TimeoutError
    end
    chunks
  end

  # Raised by MockStream#<< once the sentinel holds: unwinds the body proc
  # through the action's OWN rescue/ensure (the fanout is unsubscribed, the
  # stream closed) — the same path a client disconnect takes.
  class StreamSentinel < StandardError; end

  class MockStream
    def initialize(chunks, stop_when: nil)
      @chunks = chunks
      @stop_when = stop_when
    end

    def <<(data)
      @chunks << data
      raise StreamSentinel if @stop_when&.call(@chunks)
      self
    end

    def close(error = nil)
    end
  end

  # A real dedicated redis client that SIGNALS its first XREAD (the fanout's
  # BLOCK registration) before delegating — everything else is the real one.
  # Lets a live-tail test fire its XADD only once the fanout is blocked in
  # XREAD: deterministic LIVE delivery, never a sleep, never a backlog
  # replay masquerading as the tail.
  class XreadSignal
    def initialize(real, signalled)
      @real = real
      @signalled = signalled
    end

    def xread(*args)
      @signalled << true
      @real.xread(*args)
    end

    def close = @real.close
  end

  private

  def flatten_params(hash, prefix = nil)
    hash.flat_map do |key, value|
      full_key = prefix ? "#{prefix}[#{key}]" : key.to_s
      flatten_value(full_key, value)
    end
  end

  # Rack's bracket-array convention: repeated `key[]` entries (interleaved per
  # element, in field order) group back into an Array on the server — see
  # Rack::Utils.parse_nested_query.
  def flatten_value(full_key, value)
    case value
    when Hash  then flatten_params(value, full_key)
    when Array then value.flat_map { |item| flatten_value("#{full_key}[]", item) }
    else [[full_key, value.to_s]]
    end
  end
end
