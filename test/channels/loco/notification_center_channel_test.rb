# frozen_string_literal: true

require 'test_helper'

module Loco
  class NotificationCenterChannelTest < TC
    include ActionCable::Channel::TestCase::Behavior

    tests NotificationCenterChannel

    test 'a ping carries the sync point, OVERLAP behind now' do
      freeze_time
      uuid = SecureRandom.uuid
      stub_connection(loco_permissions: [uuid, users(:zbig)])
      subscribe

      assert_broadcast_on(NotificationCenterChannel.broadcasting_for(uuid),
                          loco: { ping: true, synced_at: Notification::Fetch::OVERLAP.ago.iso8601(6) }) do
        subscription.perform_action('loco' => { 'pong' => true }) # as the client sends it: JSON, no action
      end
    end
  end
end
