module RedmineOpenapi
  module Graphql
    # Raised for failures safe to show to the caller. Anything else is logged
    # and reported generically, so internals never leak.
    class UserFacingError < StandardError
      attr_reader :code

      def initialize(message, code: 'INVALID_INPUT')
        super(message)
        @code = code
      end
    end
  end
end
