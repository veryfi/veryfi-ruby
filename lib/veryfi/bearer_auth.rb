# frozen_string_literal: true

module Veryfi
  # Rules for client-scoped API keys: keys that start with `vrfk_` are sent
  # as `Authorization: Bearer <key>` and need no username.
  #
  # A `vrfk_` key fails early, before anything is sent, when:
  # - the client is built with an `api_version` other than {API_VERSION}
  #   (every SDK resource lives under `/api/v8/partner/...`), or
  # - a request resolves to an API version in {REFUSED_API_VERSIONS}, or
  # - a request resolves to one of {BLOCKED_ROUTES}.
  #
  # Mirrors the backend's bearer route registry (manhattan-hub, PLAT-9702).
  module BearerAuth
    KEY_PREFIX = "vrfk_"

    # The only API version the SDK's resources can use with client-scoped keys.
    API_VERSION = "v8"

    # API versions on which no route accepts client-scoped keys.
    REFUSED_API_VERSIONS = %w[v7].freeze

    USERNAME_AUTH_ONLY = "this endpoint only accepts username + API key auth"
    V7_ONLY = "global tags are only served on API v7, which only accepts username + API key auth"

    # Routes that refuse client-scoped keys, as "<METHOD> <path>" with
    # `{param}` placeholders and no trailing slash, mapped to the reason
    # shown in the error. Matched against `/api/<api_version><path>` of each
    # request, so a custom `base_url` doesn't change the result.
    BLOCKED_ROUTES = {
      "GET /api/v1/release-notifications" => USERNAME_AUTH_ONLY,
      "GET /api/v8/partner/client-keys" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/client-keys" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/client-keys/reset" => USERNAME_AUTH_ONLY,
      "DELETE /api/v8/partner/client-keys/{id}" => USERNAME_AUTH_ONLY,
      "GET /api/v8/partner/settings/tls-certificate" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/settings/tls-certificate" => USERNAME_AUTH_ONLY,
      "DELETE /api/v8/partner/settings/tls-certificate/{certificate_id}" => USERNAME_AUTH_ONLY,
      "GET /api/v8/partner/ocr-counts" => USERNAME_AUTH_ONLY,
      "GET /api/v8/partner/parse/mcp" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/any-documents/sns-process" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/bank-statements/sns-process" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/bank-statements-set/sns-process" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/bank-statements-set/sns-split" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/checks/sns-process" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/parse/sns-process" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/parse-set/sns-process" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/parse-set/sns-split" => USERNAME_AUTH_ONLY,
      "POST /api/v8/partner/split/sns-split" => USERNAME_AUTH_ONLY,
      "GET /api/v8/partner/tags" => V7_ONLY,
      "DELETE /api/v8/partner/tags/{tag_id}" => V7_ONLY
    }.freeze

    ROUTE_MATCHERS = BLOCKED_ROUTES.map do |route, reason|
      verb, template = route.split(" ", 2)
      pattern = template.split(/(\{[^}]+\})/).map { |seg| seg.start_with?("{") ? "[^/]+" : Regexp.escape(seg) }
      [route, reason, verb.downcase.to_sym, /\A#{pattern.join}\z/].freeze
    end
    ROUTE_MATCHERS.freeze
    private_constant :ROUTE_MATCHERS

    module_function

    # @param api_key [String, nil]
    # @return [Boolean] whether the key is a client-scoped (Bearer) key
    def key?(api_key)
      api_key.to_s.start_with?(KEY_PREFIX)
    end

    # @raise [ArgumentError] if a client-scoped key is paired with an API
    #   version other than {API_VERSION}
    def validate_api_version!(api_key, api_version)
      return unless key?(api_key)
      return if api_version.to_s == API_VERSION

      raise ArgumentError,
            "Client-scoped (vrfk_) API keys only work with API #{API_VERSION} " \
            "(got api_version: #{api_version.inspect})"
    end

    # @param http_verb [Symbol] e.g. `:get`
    # @param api_version [String] e.g. `"v8"`
    # @param path [String] the path below the API version, e.g. `"/partner/tags/"`
    # @raise [Veryfi::Error::UnsupportedAuth] if a client-scoped key can't
    #   call this route
    def ensure_route_allowed!(api_key, http_verb, api_version, path)
      return unless key?(api_key)

      route = "#{http_verb.to_s.upcase} #{route_path(api_version, path)}"
      reason = refusal_reason(http_verb, api_version, route)
      return unless reason

      raise Veryfi::Error::UnsupportedAuth, "Client-scoped (vrfk_) API keys can't call #{route}; #{reason}."
    end

    def route_path(api_version, path)
      relative = path.to_s.split("?", 2).first.to_s.delete_prefix("/")
      "/api/#{api_version}/#{relative}".chomp("/")
    end
    private_class_method :route_path

    def refusal_reason(http_verb, api_version, route)
      if REFUSED_API_VERSIONS.include?(api_version.to_s)
        return "API #{api_version} only accepts username + API key auth"
      end

      path = route.split(" ", 2).last
      match = ROUTE_MATCHERS.find { |_, _, verb, regex| verb == http_verb && regex.match?(path) }
      match && "#{match[1]} (blocked route: #{match[0]})"
    end
    private_class_method :refusal_reason
  end
end
