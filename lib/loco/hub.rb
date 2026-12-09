# frozen_string_literal: true

module Loco
  class Hub
    PREFIX = 'hub:'

    class << self
      def set(name, members)
        new(name).tap do |hub|
          members.each { |member| hub.add_member(member) }
        end
      end

      def get(name)
        return nil if WsConnectionStorage.instance.type("s:#{full_name(name)}") != 'set'

        new(name)
      end

      def full_name(val)
        "#{PREFIX}#{val}"
      end
    end

    attr_reader :name, :full_name

    def initialize(name)
      @name = name
      @full_name = self.class.full_name(name)
    end

    def add_member(member)
      WsConnectionStorage.instance.add(@full_name, WsConnectionIdentifier.(member))
    end

    def del_member(member)
      WsConnectionStorage.instance.rem(@full_name, WsConnectionIdentifier.(member))
    end

    def include?(member)
      WsConnectionStorage.instance.member?(@full_name, WsConnectionIdentifier.(member))
    end

    def destroy
      WsConnectionStorage.instance.del_set(@full_name)
    end

    def raw_members
      WsConnectionStorage.instance.members(@full_name)
    end

    def members(shallow: false)
      raw_members.map { WsConnectionIdentifier.locate(_1, shallow:) }
    end
  end
end
