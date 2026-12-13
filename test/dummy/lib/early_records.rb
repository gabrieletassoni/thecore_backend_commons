# frozen_string_literal: true

# Dummy app only: models defined during boot, before DefaultModuleRegistry's inherited hook is
# installed (config/application.rb requires this file before run_load_hooks), like a model a host
# initializer loads early. The engine's to_prepare catch-up gives them this gem's concerns, parents
# before children (BC-063, BC-064).
class EarlyParentRecord < ApplicationRecord
  self.table_name = 'push_subscribers'
end

class EarlyChildRecord < EarlyParentRecord; end
