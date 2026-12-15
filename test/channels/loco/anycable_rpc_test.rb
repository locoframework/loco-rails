# frozen_string_literal: true

require 'test_helper'

module Loco
  # Drives AnyCable's RPC handler the way anycable-go does: every call (connect, subscribe,
  # message, disconnect) builds a new connection + channel, only the serialized identifiers survive.
  class AnycableRpcTest < TC
    include ActionCable::TestHelper

    CHANNEL = { channel: 'Loco::NotificationCenterChannel' }.to_json

    before do
      @user = users(:zbig)
      req = ActionDispatch::TestRequest.create
      req.cookie_jar.signed[:user_id] = @user.id
      @env = AnyCable::Env.new(url: 'http://127.0.0.1:3456/cable', headers: { 'cookie' => req.cookie_jar.to_header })
      @identifiers = rpc(:connect, AnyCable::ConnectionRequest.new(env: @env)).identifiers
      @uuid = JSON.parse(@identifiers)['loco_permissions'].first
    end

    it 'keeps loco_permissions across calls' do
      assert_equal [@uuid, "user:#{@user.id}"], JSON.parse(@identifiers)['loco_permissions'].compact
    end

    it 'subscribes to the stream of the connection and registers it' do
      res = command('subscribe')

      assert_equal ["loco:notification_center:#{@uuid}"], res.streams.to_a
      assert_equal [@uuid], WsConnectionStorage.instance.members(WsConnectionIdentifier.(@user))
    end

    # a broadcast from #subscribed reaches anycable-go before the stream above is attached and is dropped
    it 'sends the uuid in the subscribe response' do
      messages = command('subscribe').transmissions.map { |t| JSON.parse(t)['message'] }

      assert_includes messages, { 'loco' => { 'uuid' => @uuid } }
    end

    it 'answers a pong on the stream of the connection' do
      command('subscribe')

      assert_broadcasts(NotificationCenterChannel.broadcasting_for(@uuid), 1) do
        # in production every RPC call is its own request, with an empty query cache
        ActiveRecord::Base.connection.clear_query_cache
        assert_no_queries { command('message', { loco: { pong: true } }.to_json) }
      end
    end

    it 'drops the connection on disconnect' do
      command('subscribe')
      rpc(:disconnect, AnyCable::DisconnectRequest.new(identifiers: @identifiers, subscriptions: [CHANNEL], env: @env))

      assert_empty WsConnectionStorage.instance.members(WsConnectionIdentifier.(@user))
    end

    private

    def command(cmd, data = nil)
      rpc(:command, AnyCable::CommandMessage.new(command: cmd, identifier: CHANNEL,
                                                 connection_identifiers: @identifiers, data:, env: @env))
    end

    def rpc(cmd, request)
      AnyCable.rpc_handler.handle(cmd, request).tap do |res|
        assert_equal :SUCCESS, res.status, res.inspect
      end
    end
  end
end
