# PaperTrail stores versions as YAML and loads them with YAML.safe_load.
# Timestamps, dates and decimals in `object_changes` need to be permitted,
# otherwise Version#changeset silently comes back empty.
ActiveSupport.on_load(:active_record) do
  ActiveRecord.yaml_column_permitted_classes |= [
    ActiveSupport::TimeWithZone, ActiveSupport::TimeZone, Time, Date, BigDecimal, Symbol
  ]
end
