# frozen_string_literal: true

require 'test_helper'

module Loco
  class PermissionsPresenterTest < TC
    describe '#indexed' do
      before do
        @uuid = SecureRandom.uuid
      end

      it 'returns objects indexed by their type' do
        res = PermissionsPresenter.indexed([@uuid, users(:zbig), nil, admin_support_members(:one)])
        expected = { string: @uuid, user: users(:zbig), 'admin/support_member': admin_support_members(:one) }
        assert_equal expected, res
      end
    end

    describe 'signed_in' do
      it 'acts as compact' do
        assert_equal [users(:zbig)], PermissionsPresenter.signed_in([nil, users(:zbig)])
      end
    end
  end
end
