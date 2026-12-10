module EnvTestHelper
  # Temporarily sets environment variables for the duration of the block.
  def with_env(vars)
    previous = vars.keys.index_with { |key| ENV[key] }
    vars.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| ENV[key] = value }
  end
end

ActiveSupport.on_load(:active_support_test_case) { include EnvTestHelper }
