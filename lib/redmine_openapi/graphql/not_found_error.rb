module RedmineOpenapi
  module Graphql
    class NotFoundError < UserFacingError
      def initialize(message = 'Record not found')
        super(message, code: 'NOT_FOUND')
      end
    end
  end
end
