# frozen_string_literal: true

module Loco
  class NotificationCenterChannel < ApplicationCable::Channel
    def subscribed
      return unless loco_permissions.is_a?(Array) && uuid.is_a?(String)

      stream_from("loco:notification_center:#{uuid}")
      transmit({ loco: { uuid: } }) # a broadcast can beat the stream subscription (AnyCable drops it)
      resource_ids.each { WsConnectionManager.add(_1, uuid) }
    end

    def unsubscribed
      resource_ids.each { WsConnectionManager.del(_1, uuid) }
    end

    def receive(payload)
      if payload.dig('loco', 'pong')
        WsConnectionManager.update(uuid) if resource_ids.any?
        broadcast_to(uuid, loco: { ping: true, synced_at: Notification::Presenter.synced_at(Time.current) })
      end
      return if payload.keys == ['loco']

      notify(payload)
    end

    private

    def uuid
      loco_permissions.first
    end

    # identifiers ("user:1"), as Loco::Permissions::Connection stores them
    def resource_ids
      loco_permissions.drop(1).compact
    end

    # loaded only for a message the app handles, never for a pong; a record that's gone is left out
    def resources
      resource_ids.filter_map { WsConnectionIdentifier.locate(_1) }
    end

    # what NotificationCenter gets: { string: uuid, user: <User>, 'admin/support_member': <Admin::SupportMember> }
    def permissions
      [uuid, *resources].index_by { _1.class.name.underscore.to_sym }
    end

    def notify(payload)
      if NotificationCenter.respond_to?(:call)
        NotificationCenter.call(permissions, payload)
      else
        DEPRECATOR.warn(
          '`NotificationCenter#received_message` is deprecated. ' \
          'Define `NotificationCenter.call(permissions, payload)` instead.'
        )
        NotificationCenter.new.received_message(permissions, payload)
      end
    end
  end
end
