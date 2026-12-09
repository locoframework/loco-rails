# frozen_string_literal: true

module Loco
  module WsConnectionIdentifier
    def self.call(resource)
      case resource
      when String then resource
      when Class then resource.name.underscore
      else "#{resource.class.name.underscore}:#{resource.id}"
      end
    end

    # the inverse of .call; a record that's gone is nil
    def self.locate(identifier, shallow: false)
      if identifier.include?(':')
        klass, id = identifier.split(':')
        klass = klass.classify.constantize
        shallow ? klass.new(id:) : klass.find_by(id:)
      else
        klass = identifier.camelize.safe_constantize
        klass.is_a?(Class) ? klass : identifier
      end
    end
  end
end
