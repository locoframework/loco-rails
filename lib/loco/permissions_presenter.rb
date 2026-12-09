# frozen_string_literal: true

module Loco
  module PermissionsPresenter
    module_function

    def indexed(loco_permissions)
      signed_in(loco_permissions).index_by { |o| o.class.name.underscore.to_sym }
    end

    def signed_in(loco_permissions)
      loco_permissions.compact
    end
  end
end
