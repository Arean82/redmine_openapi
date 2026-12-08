module RedmineOpenapi
  module Graphql
    # Batch loaders. Defined only when the graphql gem provides a dataloader;
    # otherwise the module stays empty and resolvers fall back to direct calls.
    module Sources
    end
  end
end

if defined?(GraphQL::Dataloader)
  module RedmineOpenapi
    module Graphql
      module Sources
        # Batch loads records by id so a list of issues does not run one query
        # per row for its project, author or tracker.
        class RecordSource < GraphQL::Dataloader::Source
          def initialize(model, scope = nil)
            @model = model
            @scope = scope
          end

          def fetch(ids)
            relation = @scope ? @scope.call : @model
            records = relation.where(:id => ids.uniq).index_by(&:id)
            ids.map { |id| records[id] }
          end
        end

        # Batch loads records the viewer is allowed to see. Anything hidden
        # resolves to nil instead of leaking its existence.
        class VisibleRecordSource < GraphQL::Dataloader::Source
          def initialize(model)
            @model = model
          end

          def fetch(ids)
            records = @model.visible.where(:id => ids.uniq).index_by(&:id)
            ids.map { |id| records[id] }
          end
        end
      end
    end
  end
end
