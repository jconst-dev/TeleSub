# Minimal singleton-method stub, restored after the block.
module Stubbing
  def with_stub(object, method_name, implementation)
    original = object.method(method_name)
    object.define_singleton_method(method_name, &implementation)
    yield
  ensure
    object.singleton_class.send(:remove_method, method_name)
    object.define_singleton_method(method_name, original) unless object.respond_to?(method_name)
  end
end
