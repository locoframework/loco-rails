# frozen_string_literal: true

require 'loco/broadcast'
require 'loco/notify'
require 'loco/config'
require 'loco/current'
require 'loco/helpers'
require 'loco/rails/engine'
require 'loco/hub'
require 'loco/permissions'
require 'loco/permissions_presenter'
require 'loco/ws_connection_manager'
require 'loco/ws_connection_finder'
require 'loco/ws_connection_identifier'
require 'loco/ws_connection_storage'

module Loco
  DEPRECATOR = ActiveSupport::Deprecation.new('8.0', 'Loco-Rails')

  class << self
    def configure
      yield Config
    end

    def emit(subject_or_payload, event = nil, payload: nil, data: nil, for: nil, to: nil,
             subject: nil, ws_only: false)
      for_arg = binding.local_variable_get(:for)
      to ||= for_arg
      DEPRECATOR.warn('`for:` keyword is deprecated. Use `to:` instead.') if for_arg
      return new_emit(subject_or_payload, to:, ws_only:, subject:) unless subject_or_payload.is_a?(ActiveRecord::Base)

      DEPRECATOR.warn(
        'Positional `Loco.emit(subject, event, payload:, to:)` is deprecated. ' \
        'Use `Loco.emit(payload, subject:, to:)` with `event:` inside the payload hash.'
      )
      new_emit((payload || data || {}).merge(event:), to:, ws_only:, subject: subject_or_payload)
    end

    def emit_to(recipient_s, payload)
      DEPRECATOR.warn(
        '`Loco.emit_to(recipients, payload)` is deprecated. ' \
        'Use `Loco.emit(payload, to: recipients, ws_only: true)` instead.'
      )
      new_emit(payload, to: recipient_s, ws_only: true)
    end

    def add_hub(name, members = [])
      Hub.set(name, members)
    end

    def get_hub(name)
      Hub.get(name)
    end

    def del_hub(name)
      hub = Hub.get(name)
      return false if hub.nil?

      hub.destroy
    end

    # live WebSocket connections by signed-in resource: { 'user:1' => ['<uuid>', ...], ... }
    def connections
      storage = WsConnectionStorage.instance
      res = {}
      storage.scan(all: true) do |uuid|
        next unless storage.get(uuid) == 'ok'

        storage.members("uuid:#{uuid}").each { |identifier| (res[identifier] ||= []) << uuid }
      end
      res.sort.to_h.transform_values(&:sort)
    end

    private

    def new_emit(payload, to:, ws_only:, subject: nil)
      attrs = notification_attrs(payload)
      ActiveRecord.after_all_transactions_commit do
        if ws_only
          Broadcast.new(to).(Notification::Presenter.(Notification.new(**attrs)))
        else
          Notify.(subject, recipients: to, **attrs)
        end
      end
      attrs[:idempotency_key]
    end

    def notification_attrs(payload)
      event = payload[:event] || payload[:type]
      raise ArgumentError, 'Loco.emit payload needs an :event or a :type' if event.nil?

      {
        event:,
        idempotency_key: payload[:idempotency_key] || SecureRandom.hex,
        data: payload.except(:event, :type, :idempotency_key)
      }
    end
  end
end
