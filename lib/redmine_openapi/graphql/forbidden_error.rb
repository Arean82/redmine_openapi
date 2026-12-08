module RedmineOpenapi
  module Graphql
    class ForbiddenError < UserFacingError
      def initialize(message = 'You are not allowed to perform this operation')
        super(message, code: 'FORBIDDEN')
      end
    end
  end
end
