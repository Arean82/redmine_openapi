module RedmineOpenapi
  module Graphql
    # Supplies the OpenAPI document the GraphQL schema is generated from.
    #
    # Memoised because the schema needs it once at load time. Tests and embedders
    # can inject a document instead of deriving one from the route table.
    module SpecSource
      class << self
        attr_writer :document

        def document
          @document ||= derive
        end

        def reset!
          @document = nil
          @shapes = {}
        end

        # Response shapes, sampled once and cached on disk. Only used when type
        # inference is enabled; otherwise fields keep the JSON scalar.
        def shapes
          @shapes ||= {}
        end

        private

        def derive
          return { :paths => {} } unless defined?(::Rails)

          require 'redmine_openapi/spec_builder' unless defined?(RedmineOpenapi::SpecBuilder)
          require 'redmine_openapi/spec_document' unless defined?(RedmineOpenapi::SpecDocument)
          require 'redmine_openapi/route_path' unless defined?(RedmineOpenapi::RoutePath)

          require 'redmine_openapi/api_capability' unless defined?(RedmineOpenapi::ApiCapability)

          paths, tags = RedmineOpenapi::SpecBuilder.build(
            route_descriptors,
            :api_capable => RedmineOpenapi::ApiCapability.callable,
            :api_only => true
          )
          document = RedmineOpenapi::SpecDocument.build(
            :version => RedmineOpenapi::SpecVersion::DEFAULT,
            :title => app_title,
            :server_url => '',
            :paths => paths,
            :tags => tags
          )

          @shapes = sampled_shapes(document)
          document
        rescue StandardError => e
          warn "redmine_openapi: could not derive the GraphQL schema from the OpenAPI document (#{e.class}: #{e.message})"
          { :paths => {} }
        end

        def sampled_shapes(document)
          return {} unless inference_enabled?

          require 'redmine_openapi/graphql/type_inference' unless defined?(RedmineOpenapi::Graphql::TypeInference)
          require 'redmine_openapi/graphql/shape_source' unless defined?(RedmineOpenapi::Graphql::ShapeSource)

          sampled = RedmineOpenapi::Graphql::ShapeSource.shapes(
            document,
            :cache_path => shape_cache_path,
            :fingerprint => shapes_fingerprint(document)
          )

          warn sampling_hint if sampled.empty?
          warn api_disabled_hint unless rest_api_enabled?
          sampled
        rescue StandardError => e
          warn "redmine_openapi: response sampling skipped (#{e.class}: #{e.message})"
          {}
        end

        # An operator who sees untyped JSON needs to know why, once per boot.
        # The facade is usable either way, but an operator should know that
        # API-key clients stay locked out while the setting is off.
        def api_disabled_hint
          'redmine_openapi: the REST API is disabled (Administration > Settings ' \
            '> API), so API-key clients cannot reach /openapi or /graphql. ' \
            'Signed-in HTML access still works.'
        end

        def rest_api_enabled?
          return true unless defined?(::Setting)

          ::Setting.rest_api_enabled? ? true : false
        rescue StandardError
          true
        end

        def sampling_hint
          'redmine_openapi: no response could be sampled, so every GraphQL field ' \
            'stays the JSON scalar. Response sampling needs the REST API: enable ' \
            'Administration > Settings > API > Enable REST web service, or set ' \
            'graphql_infer_types to 0 to silence this message.'
        end

        def inference_enabled?
          require 'redmine_openapi/graphql/schema_definition' unless defined?(RedmineOpenapi::Graphql::SchemaDefinition)

          RedmineOpenapi::Graphql::SchemaDefinition.type_inference_enabled?
        rescue StandardError
          false
        end

        def shape_cache_path
          return nil unless defined?(::Rails) && ::Rails.respond_to?(:root) && ::Rails.root

          ::File.join(::Rails.root.to_s, 'tmp', 'redmine_openapi_graphql_shapes.json')
        rescue StandardError
          nil
        end

        # The cache is only reused for the same set of operations. Deleting the
        # cache file forces a resample when a response shape changes.
        def shapes_fingerprint(document)
          paths = document[:paths] || document['paths'] || {}
          operations = 0
          paths.each_value { |value| operations += value.size if value.is_a?(Hash) }

          "#{paths.size}:#{operations}:#{app_title}"
        end

        def app_title
          ::Setting.app_title.to_s
        rescue StandardError
          ''
        end

        def excluded_paths
          require 'redmine_openapi/excluded_paths' unless defined?(RedmineOpenapi::ExcludedPaths)
          base = begin
            (::Setting.plugin_redmine_openapi || {})['base_path'].to_s
          rescue StandardError
            ''
          end
          base = 'openapi' if base.strip.empty?
          RedmineOpenapi::ExcludedPaths.prefixes(:base_path => base, :graphql => true)
        end

        def route_descriptors
          descriptors = []

          ::Rails.application.routes.routes.each do |route|
            path = route.path.spec.to_s
            next if excluded_paths.any? { |prefix| path.start_with?(prefix) }

            controller = route.defaults[:controller].to_s
            action = route.defaults[:action].to_s
            next if controller.empty? || action.empty?

            descriptors << {
              :path => path,
              :controller => controller,
              :action => action,
              :verb => route.verb.to_s.downcase
            }
          end

          descriptors
        end
      end
    end
  end
end
