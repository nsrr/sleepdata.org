# frozen_string_literal: true

require "test_helper"

# Unit tests for dataset methods.
class DatasetTest < ActiveSupport::TestCase
  test "pending request user is not considered a dataset user" do
    assert_equal false, datasets(:released).viewers.pluck(:id).include?(users(:two).id)
  end

  test "should find dataset by slug" do
    assert_equal datasets(:released), Dataset.find_by_param(datasets(:released).slug)
  end

  # The pre-optimization implementation, kept to guard the permissions of
  # `with_viewer_or_editor_or_approved`.
  def legacy_with_viewer_or_editor_or_approved(arg)
    joined = -> { Dataset.left_outer_joins(:data_requests, :dataset_users, organization: :organization_users) }
    joined.call.released.or(
      joined.call.where(user: arg)
    ).or(
      joined.call.merge(DatasetUser.where(user: arg))
    ).or(
      joined.call.merge(OrganizationUser.where(user: arg))
    ).or(
      joined.call.merge(
        DataRequest.where(expiration_date: nil).or(
          DataRequest.where("expiration_date >= ?", Time.zone.today)
        ).current.where(status: "approved", user: arg)
      )
    ).current.distinct
  end

  test "with_viewer_or_editor_or_approved matches legacy permissions for all users" do
    # Edge cases: expired approved request, deleted approved request, and
    # deleted dataset.
    approved = Agreement.where(status: "approved").order(:id).limit(2).to_a
    approved.first&.update_columns(expiration_date: Time.zone.today - 1.day)
    approved.second&.update_columns(deleted: true)
    Dataset.order(:id).second&.update_columns(deleted: true)

    (User.pluck(:id) + [nil]).each do |user_id|
      expected = legacy_with_viewer_or_editor_or_approved(user_id).pluck(:id).sort
      actual = Dataset.with_viewer_or_editor_or_approved(user_id).pluck(:id).sort
      assert_equal expected, actual, "viewable datasets differ for user #{user_id.inspect}"
    end
  end

  test "with_viewer_or_editor_or_approved does not return duplicate datasets" do
    User.find_each do |user|
      ids = Dataset.with_viewer_or_editor_or_approved(user.id).pluck(:id)
      assert_equal ids.uniq, ids
    end
  end
end
