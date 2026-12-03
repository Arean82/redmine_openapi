module RedmineOpenapi
  # OpenAPI versions this plugin can emit, plus the dot-free URL tokens used to
  # address a viewer. Rails dynamic segments never match a dot, so a version
  # such as "3.1.0" cannot appear in a path.
  module SpecVersion
    ALL = %w[3.0.3 3.1.0 3.2.0].freeze
    DEFAULT = '3.1.0'
    TOKENS = {'303' => '3.0.3', '310' => '3.1.0', '320' => '3.2.0'}.freeze
    DEFAULT_TOKEN = '310'

    module_function

    def valid?(value)
      ALL.include?(value.to_s)
    end

    # Returns a supported version, falling back to the default.
    def normalize(value)
      valid?(value) ? value.to_s : DEFAULT
    end

    # Returns the dot-free token for a version, falling back to the default token.
    def token_for(value)
      TOKENS.key(normalize(value)) || DEFAULT_TOKEN
    end

    # Returns the version for a token, falling back to the default version.
    def version_for(token)
      TOKENS[token.to_s] || DEFAULT
    end
  end
end
