# frozen_string_literal: true

module Loco
  class WsConnectionManager
    EXPIRATION = 60 * 3

    class << self
      # resource: a record, a class or an identifier ("user:1")
      def add(resource, uuid)
        identifier = WsConnectionIdentifier.(resource)
        storage.add(identifier, uuid)
        storage.add("uuid:#{uuid}", identifier)
        update(uuid)
        drop_stale_connections(identifier, skip: uuid)
      end

      def del(resource, uuid, skip_checker: false)
        identifier = WsConnectionIdentifier.(resource)
        storage.rem(identifier, uuid)
        storage.rem("uuid:#{uuid}", identifier)
        storage.del(uuid)
        drop_stale_connections(identifier) unless skip_checker
      end

      # the connection's own key, whichever resources it's signed in as
      def update(uuid)
        storage.set(uuid, 'ok', ex: EXPIRATION)
      end

      private

      # a connection is alive as long as its uuid key hasn't expired
      def drop_stale_connections(identifier, skip: nil)
        storage.members(identifier).each do |uuid|
          next if uuid == skip
          next if storage.get(uuid) == 'ok'

          del(identifier, uuid, skip_checker: true)
        end
      end

      def storage
        WsConnectionStorage.instance
      end
    end
  end
end
