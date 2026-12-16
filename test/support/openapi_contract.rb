require "yaml"

# Minimal OpenAPI 3.1 schema checker (type, required, enum, const, items,
# properties, $ref, allOf, oneOf) used by the contract tests. It is not a
# full JSON Schema implementation; it covers what docs/openapi.yaml uses.
module OpenapiContract
  SPEC = YAML.load_file(File.expand_path("../../docs/openapi.yaml", __dir__), aliases: true)

  module_function

  def schema(name) = SPEC.dig("components", "schemas", name) || raise("unknown schema #{name}")

  def errors_for(value, schema, path = "$")
    schema = resolve(schema)
    return [] if schema.nil? || schema.empty?

    errs = []
    if schema["allOf"]
      schema["allOf"].each { |s| errs.concat(errors_for(value, s, path)) }
    end
    if schema["oneOf"]
      matches = schema["oneOf"].count { |s| errors_for(value, s, path).empty? }
      errs << "#{path}: matches #{matches} oneOf branches" unless matches == 1
    end
    if (types = schema["type"])
      types = Array(types)
      errs << "#{path}: expected #{types.join('|')}, got #{value.class}" unless types.any? { |t| type_ok?(value, t) }
    end
    errs << "#{path}: #{value.inspect} not in #{schema['enum']}" if schema["enum"] && !schema["enum"].include?(value)
    errs << "#{path}: expected const #{schema['const']}" if schema.key?("const") && value != schema["const"]
    if value.is_a?(Hash)
      Array(schema["required"]).each { |k| errs << "#{path}.#{k}: missing" unless value.key?(k) }
      (schema["properties"] || {}).each { |k, s| errs.concat(errors_for(value[k], s, "#{path}.#{k}")) if value.key?(k) }
    end
    if value.is_a?(Array) && schema["items"]
      value.each_with_index { |v, i| errs.concat(errors_for(v, schema["items"], "#{path}[#{i}]")) }
    end
    errs
  end

  def resolve(schema)
    return schema unless schema.is_a?(Hash) && schema["$ref"]

    SPEC.dig(*schema["$ref"].delete_prefix("#/").split("/"))
  end

  def type_ok?(value, type)
    case type
    when "object" then value.is_a?(Hash)
    when "array" then value.is_a?(Array)
    when "string" then value.is_a?(String)
    when "integer" then value.is_a?(Integer)
    when "number" then value.is_a?(Numeric)
    when "boolean" then [ true, false ].include?(value)
    when "null" then value.nil?
    else true
    end
  end
end
