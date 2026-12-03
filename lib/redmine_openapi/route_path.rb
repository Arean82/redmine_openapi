module RedmineOpenapi
  # Converts Rails/Journey route path specs into valid OpenAPI path templates.
  #
  # Journey expresses optional segments as "(" ... ")" and globs as "*name".
  # OpenAPI has neither, so optional groups are expanded into one concrete
  # template per combination and every dynamic segment becomes "{name}".
  module RoutePath
    MAX_ALTERNATIVES = 16
    FORMAT_SUFFIX = '(.:format)'
    FALLBACK_OPERATION_ID = 'operation'

    module_function

    # Returns every OpenAPI template for a single route path spec.
    def templates(spec)
      stripped = spec.to_s.dup
      while (index = stripped.index(FORMAT_SUFFIX))
        stripped = stripped[0, index] + stripped[(index + FORMAT_SUFFIX.length)..].to_s
      end

      alternatives(stripped).first(MAX_ALTERNATIVES).map { |path| template(path) }.uniq
    end

    # Returns every concrete variant of a path, with each optional group
    # either present or omitted.
    def alternatives(text)
      results = ['']
      literal = +''
      index = 0

      while index < text.length
        char = text[index]

        if char == '('
          closing = matching_paren(text, index)
          if closing.nil?
            literal << char
            index += 1
            next
          end

          inner = text[(index + 1)...closing]
          prefixes = results.map { |result| result + literal }
          expansions = []
          prefixes.each do |prefix|
            expansions << prefix
            alternatives(inner).each { |inner_alternative| expansions << prefix + inner_alternative }
          end
          results = expansions
          literal = +''
          index = closing + 1
        else
          literal << char
          index += 1
        end
      end

      results.map { |result| result + literal }.uniq
    end

    # Index of the ")" that closes the "(" at open_index, or nil when unbalanced.
    def matching_paren(text, open_index)
      depth = 0
      index = open_index

      while index < text.length
        case text[index]
        when '('
          depth += 1
        when ')'
          depth -= 1
          return index if depth.zero?
        end
        index += 1
      end

      nil
    end

    # Replaces :name and *name segments with {name}.
    def template(path)
      out = +''
      index = 0

      while index < path.length
        char = path[index]

        if char == ':' || char == '*'
          stop = index + 1
          stop += 1 while stop < path.length && parameter_char?(path[stop])
          name = path[(index + 1)...stop]

          if name.empty?
            out << char
            index += 1
          else
            out << '{' << name << '}'
            index = stop
          end
        else
          out << char
          index += 1
        end
      end

      out
    end

    # Names of the path parameters declared in a template, in order of appearance.
    def parameter_names(template)
      names = []
      index = 0

      while (opening = template.index('{', index))
        closing = template.index('}', opening + 1)
        break if closing.nil?

        name = template[(opening + 1)...closing]
        names << name unless name.empty? || names.include?(name)
        index = closing + 1
      end

      names
    end

    # Builds an operationId that is unique across the whole specification.
    # The registry is shared by the caller for the duration of one build.
    def operation_id(verb, controller, action, registry = {})
      candidate = "#{verb}_#{controller}_#{action}".each_char.map do |char|
        operation_id_char?(char) ? char : '_'
      end.join
      candidate = FALLBACK_OPERATION_ID if candidate.empty?

      seen = registry[candidate]
      if seen.nil?
        registry[candidate] = 0
        candidate
      else
        registry[candidate] = seen + 1
        "#{candidate}_#{seen + 1}"
      end
    end

    def parameter_char?(char)
      char == '_' ||
        ('a'..'z').cover?(char) ||
        ('A'..'Z').cover?(char) ||
        ('0'..'9').cover?(char)
    end

    def operation_id_char?(char)
      parameter_char?(char)
    end
  end
end
