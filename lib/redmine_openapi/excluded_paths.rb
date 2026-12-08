module RedmineOpenapi
  # One source of truth for which routes never appear in the specification.
  #
  # Framework mount points are fixed by Rails; everything else is the plugin's
  # own surface, taken from configuration so a renamed base path stays correct.
  module ExcludedPaths
    FRAMEWORK_MOUNTS = %w[/rails /assets /cable].freeze
    GRAPHQL_PATHS = %w[/graphql /graphql_docs].freeze

    module_function

    # base_path: the configured documentation prefix, without slashes.
    # graphql:   whether the GraphQL routes are registered.
    def prefixes(base_path:, graphql: false)
      list = FRAMEWORK_MOUNTS.map { |mount| mount }
      list << "/#{base_path}"
      list << "/#{base_path}_viewer"
      list.concat(GRAPHQL_PATHS) if graphql
      list.uniq
    end
  end
end
