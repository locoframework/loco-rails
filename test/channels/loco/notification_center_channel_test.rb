# frozen_string_literal: true

require 'test_helper'

module Loco
  class NotificationCenterChannelTest < TCWithMocks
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

    # the mixin identifies signed-in resources by strings ("user:1"), a manual `loco_permissions` may hold records
    describe 'a message from the client' do
      [-> { "user:#{users(:zbig).id}" }, -> { users(:zbig) }].each_with_index do |resource, i|
        it "reaches NotificationCenter with the signed-in records (form #{i})" do
          uuid = SecureRandom.uuid
          stub_connection(loco_permissions: [uuid, instance_exec(&resource)])
          subscribe
          expect(NotificationCenter).to receive(:call).with({ string: uuid, user: users(:zbig) }, { 'type' => 'PING' })

          subscription.perform_action('type' => 'PING')
        end
      end
    end

    it 'answers a pong without loading the signed-in records, even gone ones' do
      uuid = SecureRandom.uuid
      stub_connection(loco_permissions: [uuid, 'user:0'])
      subscribe

      assert_broadcasts(NotificationCenterChannel.broadcasting_for(uuid), 1) do
        assert_no_queries { subscription.perform_action('loco' => { 'pong' => true }) }
      end
    end

    # AnyCable runs every command on a new channel instance: only the connection identifiers survive
    describe 'on a channel instance that did not run #subscribed' do
      before do
        @uuid = SecureRandom.uuid
        stub_connection(loco_permissions: [@uuid, users(:zbig)])
        subscribe
        @fresh = NotificationCenterChannel.new(connection, subscription.identifier)
      end

      it 'answers a pong on the stream of the connection' do
        assert_broadcasts(NotificationCenterChannel.broadcasting_for(@uuid), 1) do
          @fresh.perform_action('loco' => { 'pong' => true })
        end
      end

      it 'drops the connection on unsubscribe' do
        @fresh.unsubscribe_from_channel

        assert_empty WsConnectionStorage.instance.members(WsConnectionIdentifier.(users(:zbig)))
      end
    end
  end
end
