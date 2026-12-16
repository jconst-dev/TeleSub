require "test_helper"

class TransactionalTest < ActiveSupport::TestCase
  # The test runs inside a transaction (transactional tests), so simulate the
  # top level by stubbing transaction_open? on the connection.
  def at_top_level(&block)
    with_stub(ActiveRecord::Base.connection, :transaction_open?, ->(*) { false }, &block)
  end

  test "retries transient lock conflicts and then succeeds" do
    calls = 0
    result = at_top_level do
      with_stub(Transactional, :sleep, ->(*) { }) do
        Transactional.run do
          calls += 1
          raise ActiveRecord::Deadlocked, "deadlock" if calls < 3
          :done
        end
      end
    end
    assert_equal [ :done, 3 ], [ result, calls ]
  end

  test "gives up after the maximum number of attempts" do
    calls = 0
    at_top_level do
      with_stub(Transactional, :sleep, ->(*) { }) do
        assert_raises(ActiveRecord::SerializationFailure) do
          Transactional.run { calls += 1; raise ActiveRecord::SerializationFailure, "conflict" }
        end
      end
    end
    assert_equal Transactional::MAX_ATTEMPTS, calls
  end

  test "never retries inside an outer transaction (the outer one owns the retry)" do
    calls = 0
    assert_raises(ActiveRecord::Deadlocked) { Transactional.run { calls += 1; raise ActiveRecord::Deadlocked, "x" } }
    assert_equal 1, calls
  end

  test "does not retry non-transient errors" do
    calls = 0
    at_top_level { assert_raises(ActiveRecord::RecordInvalid) { Transactional.run { calls += 1; Customer.create! } } }
    assert_equal 1, calls
  end
end
