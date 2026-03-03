# frozen_string_literal: true

require "cases/helper"

class PostgreSQLTypeMappingRegistrationTest < ActiveRecord::PostgreSQLTestCase
  def setup
    @adapter_class = ActiveRecord::ConnectionAdapters::PostgreSQLAdapter
    @adapter_class.clear_type_mapping_callbacks!
  end

  def teardown
    @adapter_class.clear_type_mapping_callbacks!
  end

  def test_register_type_mapping_with_block
    called = false
    @adapter_class.register_type_mapping do |type_map|
      called = true
      assert_kind_of ActiveRecord::Type::HashLookupTypeMap, type_map
    end

    ActiveRecord::Base.lease_connection.reload_type_map
    assert called
  end

  def test_register_requires_block
    assert_raises(ArgumentError) { @adapter_class.register_type_mapping }
  end

  def test_custom_type_is_registered
    @adapter_class.register_type_mapping do |type_map|
      type_map.register_type("test_custom") { ActiveRecord::Type::String.new }
    end

    ActiveRecord::Base.lease_connection.reload_type_map
    type_map = ActiveRecord::Base.lease_connection.send(:type_map)
    assert type_map.key?("test_custom")
  end
end

class PostgreSQLTypeCacheFetcherTest < ActiveRecord::PostgreSQLTestCase
  def setup
    @adapter_class = ActiveRecord::ConnectionAdapters::PostgreSQLAdapter
  end

  def teardown
    @adapter_class.type_map_cache_fetcher = nil
  end

  def test_type_map_cache_fetcher_is_called_with_adapter_and_block
    received_adapter = nil
    @adapter_class.type_map_cache_fetcher = ->(adapter, &fetch) {
      received_adapter = adapter
      fetch.call
    }
    ActiveRecord::Base.lease_connection.reload_type_map
    assert_instance_of @adapter_class, received_adapter
  end

  def test_type_map_cache_fetcher_block_returns_serializable_rows
    rows = nil
    @adapter_class.type_map_cache_fetcher = ->(adapter, &fetch) {
      rows = fetch.call
    }
    ActiveRecord::Base.lease_connection.reload_type_map
    assert_kind_of Array, rows
    assert rows.all? { |r| r.is_a?(Hash) }, "expected all rows to be Hashes"
    assert rows.all? { |r| r.key?("oid") }, "expected all rows to have 'oid' key"
  end

  def test_type_map_cache_fetcher_can_serve_cached_rows_without_querying_database
    # First pass: collect rows
    cached_rows = nil
    @adapter_class.type_map_cache_fetcher = ->(adapter, &fetch) { cached_rows = fetch.call }
    ActiveRecord::Base.lease_connection.reload_type_map

    # Second pass: serve from cache, expect no pg_type queries
    @adapter_class.type_map_cache_fetcher = ->(_adapter, &_fetch) { cached_rows }
    assert_queries_count(0, include_schema: true) do
      ActiveRecord::Base.lease_connection.reload_type_map
    end

    # Type map remains functional
    type_map = ActiveRecord::Base.lease_connection.send(:type_map)
    assert type_map.key?("integer")
  end

  def test_type_map_cache_fetcher_is_not_called_for_targeted_oid_reloads
    fetch_calls = 0
    @adapter_class.type_map_cache_fetcher = ->(adapter, &fetch) {
      fetch_calls += 1
      fetch.call
    }
    # Simulate the targeted single-OID reload path (as called by get_oid_type)
    ActiveRecord::Base.lease_connection.send(:load_additional_types, [23])
    assert_equal 0, fetch_calls
  end
end
