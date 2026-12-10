# PaperTrail stores `object` and `object_changes` as YAML and reads them back
# with Rails' safe YAML loader, which only allows the classes listed in
# `ActiveRecord.yaml_column_permitted_classes` (by default just Symbol).
# Our versioned models have date, datetime and decimal columns, so without
# these entries `Version#changeset` and `#reify` fail with
# Psych::DisallowedClass (and `changeset` silently returns {}).
Rails.application.config.after_initialize do
  ActiveRecord.yaml_column_permitted_classes |= [
    Symbol,
    Date,
    Time,
    BigDecimal,
    ActiveSupport::TimeWithZone,
    ActiveSupport::TimeZone,
    ActiveSupport::HashWithIndifferentAccess
  ]
end
