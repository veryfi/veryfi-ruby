# frozen_string_literal: true

require "spec_helper"

RSpec.describe Veryfi::Request do
  include_context :with_veryfi_client

  describe "request headers" do
    let(:expected_headers) do
      {
        "User-Agent": "Ruby Veryfi-Ruby/#{Veryfi::VERSION}",
        Accept: "application/json",
        "Content-Type": "application/json",
        "Client-Id": "fBvJLm1zCJ8Doxf94mMrpbrkDp8nr",
        Authorization: "apikey john_doe:123456"
      }
    end

    it "adds necessary headers to the request" do
      stub_request(:get, "https://api.veryfi.com/api/v8/partner/documents/")
        .with(headers: expected_headers)
        .to_return(body: [{ id: 1 }].to_json)

      response = client.document.all

      expect(response).to contain_exactly({ "id" => 1 })
    end
  end

  describe "authorization header" do
    def request_for(username:, api_key:)
      described_class.new("cid", nil, username, api_key, "https://api.veryfi.com/api/", "v8", 30)
    end

    it "uses the legacy apikey format for standard keys" do
      req = request_for(username: "john_doe", api_key: "123456")
      expect(req.send(:default_headers)["Authorization"]).to eq("apikey john_doe:123456")
    end

    it "uses Bearer for client-scoped vrfk_ keys, with no username" do
      req = request_for(username: nil, api_key: "vrfk_abc123")
      expect(req.send(:default_headers)["Authorization"]).to eq("Bearer vrfk_abc123")
    end

    it "uses Bearer for vrfk_ keys even when a username is present" do
      req = request_for(username: "john_doe", api_key: "vrfk_xyz")
      expect(req.send(:default_headers)["Authorization"]).to eq("Bearer vrfk_xyz")
    end

    it "uses the legacy format when vrfk_ appears but is not the prefix" do
      req = request_for(username: "john_doe", api_key: "xvrfk_abc123")
      expect(req.send(:default_headers)["Authorization"]).to eq("apikey john_doe:xvrfk_abc123")
    end

    it "matches the prefix case-sensitively" do
      req = request_for(username: "john_doe", api_key: "VRFK_abc123")
      expect(req.send(:default_headers)["Authorization"]).to eq("apikey john_doe:VRFK_abc123")
    end
  end

  describe "client-scoped (vrfk_) key without a username" do
    let(:bearer_client) do
      Veryfi::Client.new(
        client_id: "fBvJLm1zCJ8Doxf94mMrpbrkDp8nr",
        client_secret: "FDPXbxHTrSKPAVOJGoB0doUWhJmmbcm3ajFTwtclagdlygkp3yuIMJjirFbO1oKGC4nr",
        api_key: "vrfk_abc123"
      )
    end

    it "sends Bearer auth alongside Client-Id and the request signature" do
      stub = stub_request(:get, "https://api.veryfi.com/api/v8/partner/documents/")
             .with(headers: { "Authorization" => "Bearer vrfk_abc123", "Client-Id" => "fBvJLm1zCJ8Doxf94mMrpbrkDp8nr" })
             .with { |req| (%w[X-Veryfi-Request-Signature X-Veryfi-Request-Timestamp] - req.headers.keys).empty? }
             .to_return(body: [{ id: 1 }].to_json)

      bearer_client.document.all

      expect(stub).to have_been_requested
    end

    it "rejects a vrfk_ key with a non-v8 API version" do
      build = -> { Veryfi::Client.new(client_id: "cid", client_secret: "cs", api_key: "vrfk_abc123", api_version: "v7") }

      expect(&build).to raise_error(ArgumentError, /Client-scoped \(vrfk_\) API keys only work with API v8/)
    end

    it "rejects a vrfk_ key with a non-v8 API version set through Veryfi.configure" do
      Veryfi.configure do |c|
        c.client_id = "cid"
        c.client_secret = "cs"
        c.api_key = "vrfk_abc123"
        c.api_version = "v7"
      end

      expect { Veryfi.client }.to raise_error(ArgumentError, /only work with API v8/)
    ensure
      Veryfi.reset!
    end

    it "accepts a vrfk_ key with API v8" do
      client = Veryfi::Client.new(client_id: "cid", client_secret: "cs", api_key: "vrfk_abc123", api_version: "v8")

      expect(client.api_url).to eq("https://api.veryfi.com/api/v8")
    end

    it "still accepts a legacy key with API v7" do
      client = Veryfi::Client.new(
        client_id: "cid", client_secret: "cs", username: "john_doe", api_key: "123456", api_version: "v7"
      )

      expect(client.api_url).to eq("https://api.veryfi.com/api/v7")
      expect(client.request.send(:default_headers)["Authorization"]).to eq("apikey john_doe:123456")
    end

    it "can be built through Veryfi.configure without a username" do
      Veryfi.configure do |c|
        c.client_id = "cid"
        c.client_secret = "cs"
        c.api_key = "vrfk_abc123"
      end

      expect(Veryfi.client.request.send(:default_headers)["Authorization"]).to eq("Bearer vrfk_abc123")
    ensure
      Veryfi.reset!
    end
  end

  describe "routes that don't accept client-scoped (vrfk_) keys" do
    let(:bearer_client) do
      Veryfi::Client.new(client_id: "cid", client_secret: "cs", api_key: "vrfk_abc123")
    end
    let!(:any_request) { stub_request(:any, /api\.veryfi\.com/).to_return(body: { tags: [] }.to_json) }

    it "raises before sending for tag.all (GET /partner/tags)" do
      expect { bearer_client.tag.all }.to raise_error(
        Veryfi::Error::UnsupportedAuth,
        "Client-scoped (vrfk_) API keys can't call GET /api/v8/partner/tags; global tags are only served on " \
        "API v7, which only accepts username + API key auth (blocked route: GET /api/v8/partner/tags)."
      )
      expect(any_request).not_to have_been_requested
    end

    it "raises before sending for tag.delete (DELETE /partner/tags/{tag_id})" do
      expect { bearer_client.tag.delete(42) }.to raise_error(
        Veryfi::Error::UnsupportedAuth,
        %r{can't call DELETE /api/v8/partner/tags/42; .*\(blocked route: DELETE /api/v8/partner/tags/\{tag_id\}\)}
      )
      expect(any_request).not_to have_been_requested
    end

    it "blocks tag calls even with a custom base_url" do
      local = Veryfi::Client.new(client_id: "c", client_secret: "s", api_key: "vrfk_x", base_url: "http://localhost:8000/")

      expect { local.tag.all }.to raise_error(Veryfi::Error::UnsupportedAuth)
    end

    Veryfi::BearerAuth::BLOCKED_ROUTES.each_key do |route|
      it "raises before sending for #{route}" do
        verb, template = route.split(" ", 2)
        version, path = template.delete_prefix("/api/").split("/", 2)
        req = described_class.new("cid", "cs", nil, "vrfk_abc123", "https://api.veryfi.com/api/", version, 30)
        resolved = "/#{path.gsub(/\{[^}]+\}/, '7')}/"
        call = -> { req.public_send(verb.downcase, resolved, *(verb == "DELETE" ? [] : [{}])) }

        expect(&call).to raise_error(Veryfi::Error::UnsupportedAuth, /can't call #{verb} /)
        expect(any_request).not_to have_been_requested
      end
    end

    it "raises with a clear message for raw requests to refused routes" do
      expect { bearer_client.request.get("/partner/client-keys/") }.to raise_error(
        Veryfi::Error::UnsupportedAuth, %r{can't call GET /api/v8/partner/client-keys; this endpoint only accepts}
      )
    end

    it "refuses every route on API v7 before sending" do
      v7 = described_class.new("cid", "cs", nil, "vrfk_abc123", "https://api.veryfi.com/api/", "v7", 30)

      expect { v7.get("/partner/documents/") }.to raise_error(Veryfi::Error::UnsupportedAuth, /API v7 only accepts/)
      expect(any_request).not_to have_been_requested
    end

    it "allows v1 routes that accept Bearer keys" do
      v1 = described_class.new("cid", "cs", nil, "vrfk_abc123", "https://api.veryfi.com/api/", "v1", 30)
      v1.get("/partner/settings/api-keys/verify")

      expect(a_request(:get, "https://api.veryfi.com/api/v1/partner/settings/api-keys/verify")).to have_been_made
    end

    it "does not block routes opened by PLAT-9702 (tax lines, POST parse/mcp, schema, blueprints)" do
      bearer_client.tax_line.all(1)
      bearer_client.request.post("/partner/parse/mcp", {})
      bearer_client.request.get("/partner/documents/schema")
      bearer_client.request.get("/partner/blueprints")

      expect(any_request).to have_been_requested.times(4)
    end

    it "is rescuable as a VeryfiError" do
      expect { bearer_client.tag.all }.to raise_error(Veryfi::Error::VeryfiError)
    end

    it "still sends document tag calls" do
      bearer_client.document_tag.all(1)
      bearer_client.w2.tags(1)

      expect(a_request(:get, "https://api.veryfi.com/api/v8/partner/documents/1/tags/")).to have_been_made
      expect(a_request(:get, "https://api.veryfi.com/api/v8/partner/w2s/1/tags")).to have_been_made
    end

    it "does not block a legacy key" do
      client.tag.all
      client.tag.delete(42)

      expect(a_request(:get, "https://api.veryfi.com/api/v8/partner/tags/")).to have_been_made
      expect(a_request(:delete, "https://api.veryfi.com/api/v8/partner/tags/42")).to have_been_made
    end
  end

  context "when server responds with 400 error" do
    before do
      stub_request(:get, /\.*/).to_return(status: 400, body: '{"code": 400, "error": "Bad Request"}')
    end

    let(:expected_error) do
      <<~TEXT.chomp
        {
          "code": 400,
          "error": "Bad Request"
        }
      TEXT
    end

    it "raises error" do
      expect { client.document.all }.to raise_error(
        Veryfi::Error::VeryfiError,
        expected_error
      )
    end
  end

  context "when server responds with 400 error and details" do
    before do
      stub_request(:get, /\.*/).to_return(
        status: 400,
        body: <<-JSON
          {
            "code": 400,
            "error": "Bad Request",
            "details": [
              {
                "type": "value_error",
                "loc": [],
                "msg": "Value error, Only one of ..."
              }
            ]
          }
        JSON
      )
    end

    let(:expected_error) do
      <<~TEXT.chomp
        {
          "code": 400,
          "error": "Bad Request",
          "details": [
            {
              "type": "value_error",
              "loc": [],
              "msg": "Value error, Only one of ..."
            }
          ]
        }
      TEXT
    end

    it "raises error" do
      expect { client.document.all }.to raise_error(
        Veryfi::Error::VeryfiError
      ) { |error|
        expect(error.to_s).to eq(expected_error)
      }
    end
  end

  describe "stale connection recovery" do
    let(:request) do
      described_class.new("cid", nil, "u", "k", "https://api.veryfi.com/api/", "v8", 30)
    end

    let(:endpoint) { "https://api.veryfi.com/api/v8/partner/documents/" }

    it "retries once after a closed-socket ReadTimeout" do
      stub_request(:get, endpoint)
        .to_raise(Faraday::TimeoutError.new("Net::ReadTimeout with #<TCPSocket:(closed)>")).then
        .to_return(status: 200, body: '[{"id":1}]')

      expect { request.get("/partner/documents/") }.not_to raise_error
    end

    it "re-raises Faraday::TimeoutError when the socket is not closed" do
      stub_request(:get, endpoint)
        .to_raise(Faraday::TimeoutError.new("execution expired"))

      expect { request.get("/partner/documents/") }.to raise_error(Faraday::TimeoutError, /execution expired/)
    end
  end

  context "when server responds with empty body" do
    before do
      stub_request(:get, /\.*/).to_return(status: 501, body: "")
    end

    it "raises error" do
      expect { client.document.all }.to raise_error(
        Veryfi::Error::VeryfiError,
        "501"
      )
    end
  end
end
