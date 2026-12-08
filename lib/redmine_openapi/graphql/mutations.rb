module RedmineOpenapi
  module Graphql
    module Mutations
      # Permission that governs approving, rejecting and reverting a proposal.
      # Owned by redmine_sensei; only used when that model exists.
      PROPOSAL_REVIEW_PERMISSION = :review_sensei_proposals
    end
  end
end

if defined?(GraphQL::Schema::Mutation)
  module RedmineOpenapi
    module Graphql
      module Mutations
        class ErrorType < GraphQL::Schema::Object
          graphql_name 'MutationError'
          field :message, String, null: false
          field :code, String, null: false
        end

        class BaseMutation < GraphQL::Schema::Mutation
          field :errors, [ErrorType], null: false

          private

          def current_user
            context[:current_user]
          end

          def require_signed_in!
            return current_user if current_user && current_user.logged?

            raise RedmineOpenapi::Graphql::AuthenticationError
          end

          def error_payload(error)
            {
              :message => error.message,
              :code => error.respond_to?(:code) ? error.code : 'ERROR'
            }
          end

          def failure(error)
            { :errors => [error_payload(error)] }
          end
        end

        if defined?(::SenseiProposal)
          # Shared authorisation for the three proposal transitions.
          module ProposalAuthorization
            private

            def authorize_proposal!(id)
              user = require_signed_in!
              proposal = ::SenseiProposal.find_by(:id => id)
              raise RedmineOpenapi::Graphql::NotFoundError, 'Proposal not found' if proposal.nil?

              project = proposal.project
              unless project && user.allowed_to?(PROPOSAL_REVIEW_PERMISSION, project)
                raise RedmineOpenapi::Graphql::ForbiddenError
              end

              proposal
            end

            # Every write goes through RedmineSensei::Applier when it is present,
            # so workflow and safe-attribute rules are the same as the web UI.
            def applier_for(proposal, note)
              unless defined?(::RedmineSensei::Applier)
                raise RedmineOpenapi::Graphql::UserFacingError.new(
                  'The proposal applier is unavailable in this installation',
                  :code => 'UNAVAILABLE'
                )
              end

              ::RedmineSensei::Applier.new(proposal, :user => current_user, :note => note)
            end

            def translate_applier_error(error)
              RedmineOpenapi::Graphql::UserFacingError.new(error.message, :code => 'APPLY_FAILED')
            end

            # Mirrors the web UI's reject rule: only a pending proposal can be
            # rejected, and a reason must be one the model declares.
            def reject_proposal!(proposal, note, reason)
              unless proposal.pending?
                raise RedmineOpenapi::Graphql::UserFacingError.new(
                  'Only a pending proposal can be rejected', :code => 'NOT_PENDING'
                )
              end

              reason = reason.to_s.strip
              reason = nil if reason.empty?
              if reason && !::SenseiProposal::REJECTION_REASONS.include?(reason)
                raise RedmineOpenapi::Graphql::UserFacingError.new(
                  "Unknown rejection reason: #{reason}", :code => 'INVALID_REASON'
                )
              end

              proposal.update!(
                :status => 'rejected',
                :reviewed_by_id => current_user.id,
                :rejection_reason => reason
              )

              if defined?(::SenseiAuditEntry)
                ::SenseiAuditEntry.record(
                  :rejected,
                  :proposal => proposal,
                  :user => current_user,
                  :details => { :note => note.to_s, :reason => reason.to_s }
                )
              end

              proposal
            end
          end

          class ApproveProposal < BaseMutation
            include ProposalAuthorization

            graphql_name 'ApproveProposal'
            description 'Applies a pending proposal to its issue. Requires the proposal review permission.'

            argument :id, ID, required: true
            argument :note, String, required: false
            field :proposal, Types::ProposalType, null: true

            def resolve(id:, note: nil)
              proposal = authorize_proposal!(id)
              applier_for(proposal, note).apply!
              { :proposal => proposal.reload, :errors => [] }
            rescue ::RedmineSensei::Applier::Error => e
              failure(translate_applier_error(e))
            rescue RedmineOpenapi::Graphql::UserFacingError => e
              failure(e)
            end
          end

          class RejectProposal < BaseMutation
            include ProposalAuthorization

            graphql_name 'RejectProposal'
            description 'Rejects a pending proposal without touching its issue. Requires the proposal review permission.'

            argument :id, ID, required: true
            argument :note, String, required: false
            argument :reason, String, required: false,
                     description: "One of: #{SenseiProposal::REJECTION_REASONS.join(', ')}"
            field :proposal, Types::ProposalType, null: true

            def resolve(id:, note: nil, reason: nil)
              proposal = authorize_proposal!(id)
              reject_proposal!(proposal, note, reason)
              { :proposal => proposal.reload, :errors => [] }
            rescue RedmineOpenapi::Graphql::UserFacingError => e
              failure(e)
            end
          end

          class RevertProposal < BaseMutation
            include ProposalAuthorization

            graphql_name 'RevertProposal'
            description 'Undoes an applied proposal. Requires the proposal review permission.'

            argument :id, ID, required: true
            argument :note, String, required: false
            field :proposal, Types::ProposalType, null: true

            def resolve(id:, note: nil)
              proposal = authorize_proposal!(id)
              applier_for(proposal, note).revert!
              { :proposal => proposal.reload, :errors => [] }
            rescue ::RedmineSensei::Applier::Error => e
              failure(translate_applier_error(e))
            rescue RedmineOpenapi::Graphql::UserFacingError => e
              failure(e)
            end
          end

          class MutationType < Types::BaseObject
            graphql_name 'Mutation'

            field :approve_proposal, mutation: ApproveProposal,
                  description: 'Applies a pending proposal to its issue.'
            field :reject_proposal, mutation: RejectProposal,
                  description: 'Rejects a pending proposal without touching its issue.'
            field :revert_proposal, mutation: RevertProposal,
                  description: 'Undoes an applied proposal.'
          end
        end

        # Applies mutation fields registered by other plugins.
        def self.apply_mutation_extensions!(mutation_type, registry)
          applied = mutation_type.instance_variable_get(:@applied_extensions) || []
          registry.mutation_fields.each do |name, block|
            next if applied.include?(name)

            begin
              block.call(mutation_type)
              applied << name
            rescue StandardError => e
              warn "redmine_openapi: GraphQL mutation extension #{name} failed (#{e.class}: #{e.message})"
            end
          end
          mutation_type.instance_variable_set(:@applied_extensions, applied)
        end
      end
    end
  end
else
  module RedmineOpenapi
    module Graphql
      module Mutations
      end
    end
  end
end
