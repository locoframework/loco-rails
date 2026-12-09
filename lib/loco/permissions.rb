# frozen_string_literal: true

module Loco
  module Permissions
    module Controller
      def loco_permissions
        Loco::Config.resources.call(self)
      end
    end

    module Connection
      extend ActiveSupport::Concern

      included do
        identified_by :loco_permissions
        prepend ConnectWrapper
      end

      module ConnectWrapper
        def connect
          # identifiers ("user:1"), not records: a connection restored from them (AnyCable) needs no DB lookup
          resources = Loco::Config.resources.call(self).compact.map { Loco::WsConnectionIdentifier.(_1) }
          self.loco_permissions = [SecureRandom.uuid, *resources]
          super
        end
      end
    end
  end
end
