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
        # the same stream as notifications, so every one broadcast before is already delivered:
        # an idle client keeps its sync point fresh and isn't mistaken for one offline past retention
        broadcast_to(uuid, loco: { ping: true, synced_at: Notification::Presenter.synced_at(Time.current) })
      end
      return if payload.keys == ['loco']

      notify(PermissionsPresenter.indexed([uuid, *resources]), payload)
    end

    private

    def uuid
      PermissionsPresenter.signed_in(loco_permissions).first
    end

    # the mixin stores identifiers ("user:1"), a manual `loco_permissions` may hold records
    def resource_ids
      loco_permissions.compact.drop(1).map { WsConnectionIdentifier.(_1) }
    end

    # loaded only for a message the app handles, never for a pong; a record that's gone is left out
    def resources
      loco_permissions.compact.drop(1).filter_map { _1.is_a?(String) ? WsConnectionIdentifier.locate(_1) : _1 }
    end

    def notify(permissions, payload)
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
