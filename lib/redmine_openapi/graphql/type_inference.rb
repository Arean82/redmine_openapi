module RedmineOpenapi
  module Graphql
    # Derives a type descriptor from a JSON value.
    #
    # A descriptor is a plain hash, so it can be cached and compared without
    # holding on to GraphQL classes:
    #
    #   { :kind => :object,  :fields => { 'id' => { :kind => :scalar, :type => 'Int' } } }
    #   { :kind => :array,   :items  => descriptor }
    #   { :kind => :scalar,  :type   => 'String' | 'Int' | 'Float' | 'Boolean' }
    #   { :kind => :json }
    #
    # The descriptor is read off a real response, never guessed: a value the
    # response does not show produces no field. Anything that cannot be typed
    # safely collapses to :json, which the generator renders as the JSON scalar.
    module TypeInference
      SCALAR_TYPES = %w[String Int Float Boolean].freeze
      MAX_DEPTH = 8

      module_function

      def descriptor(value, depth = 0)
        return json if depth > MAX_DEPTH

        case value
        when Hash then object_descriptor(value, depth)
        when Array then array_descriptor(value, depth)
        when Integer then scalar('Int')
        when Float then scalar('Float')
        when TrueClass, FalseClass then scalar('Boolean')
        when String then scalar('String')
        when NilClass then json
        else json
        end
      end

      def object_descriptor(hash, depth)
        fields = {}

        hash.each do |key, value|
          name = key.to_s
          next if name.empty?

          fields[name] = descriptor(value, depth + 1)
        end

        return json if fields.empty?

        { :kind => :object, :fields => fields }
      end

      def array_descriptor(array, depth)
        items = array.inject(nil) do |merged, value|
          merge(merged, descriptor(value, depth + 1))
        end

        { :kind => :array, :items => items || json }
      end

      def scalar(type)
        { :kind => :scalar, :type => type }
      end

      def json
        { :kind => :json }
      end

      # Combines two descriptors for the same position. Object fields are
      # unioned because a later record may carry a key the first did not.
      def merge(first, second)
        return second if first.nil?
        return first if second.nil?

        kind = first[:kind]

        if kind != second[:kind]
          return json
        end

        case kind
        when :scalar
          first[:type] == second[:type] ? first : json
        when :array
          { :kind => :array, :items => merge(first[:items], second[:items]) }
        when :object
          merged = first[:fields].dup
          second[:fields].each do |name, descriptor|
            merged[name] = merged.key?(name) ? merge(merged[name], descriptor) : descriptor
          end
          { :kind => :object, :fields => merged }
        else
          json
        end
      end

      # Stable signature so identical shapes share one GraphQL type.
      def signature(descriptor)
        return 'json' if descriptor.nil?

        case descriptor[:kind]
        when :scalar then "s:#{descriptor[:type]}"
        when :array then "a<#{signature(descriptor[:items])}>"
        when :object
          inner = descriptor[:fields].sort.map { |name, value| "#{name}=#{signature(value)}" }.join(',')
          "o{#{inner}}"
        else
          'json'
        end
      end
    end
  end
end
