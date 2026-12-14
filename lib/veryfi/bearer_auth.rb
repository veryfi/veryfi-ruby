# frozen_string_literal: true

require "uri"

module Veryfi
  # Rules for client-scoped API keys: keys that start with `vrfk_` are sent
  # as `Authorization: Bearer <key>` and need no username.
  module BearerAuth
    KEY_PREFIX = "vrfk_"

    # The only API version that accepts client-scoped keys.
    API_VERSION = "v8"

    # Routes a client-scoped key can't call, as "<METHOD> <path>" with
    # `{param}` placeholders, matched against the resolved request URL's path
    # (trailing slash ignored). Calling one raises
    # {Veryfi::Error::UnsupportedAuth} before anything is sent.
    # Global tags only exist on v7 on the backend.
    BLOCKED_ROUTES = [
      "GET /api/v8/partner/tags",
      "DELETE /api/v8/partner/tags/{id}"
    ].freeze

    ROUTE_MATCHERS = BLOCKED_ROUTES.map do |route|
      verb, template = route.split(" ", 2)
      pattern = template.split(/(\{[^}]+\})/).map { |seg| seg.start_with?("{") ? "[^/]+" : Regexp.escape(seg) }
      [route, verb.downcase.to_sym, /\A#{pattern.join}\z/].freeze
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
    # @param url [String] the fully resolved request URL
    # @raise [Veryfi::Error::UnsupportedAuth] if a client-scoped key is used
    #   on one of {BLOCKED_ROUTES}
    def ensure_route_allowed!(api_key, http_verb, url)
      return unless key?(api_key)

      path = URI.parse(url).path.chomp("/")
      route, = ROUTE_MATCHERS.find { |_, verb, regex| verb == http_verb && regex.match?(path) }
      return unless route

      raise Veryfi::Error::UnsupportedAuth,
            "Client-scoped (vrfk_) API keys can't call #{route}; " \
            "this endpoint only accepts username + API key auth."
    end
  end
end
