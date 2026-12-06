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

  test "recompute_cached_stats! counts only current files and current version variables" do
    dataset = datasets(:released)
    expected_files = dataset.dataset_files.current.where(is_file: true)
    assert_operator expected_files.count, :>, 0
    # Deleted files, folders, and other dataset versions must not be counted.
    deleted = dataset.dataset_files.current.where(is_file: true).first
    deleted.update_columns(deleted: true)
    expected_files = dataset.dataset_files.current.where(is_file: true)
    other_version = dataset_versions(:released_two)
    assert_not_equal dataset.dataset_version_id, other_version.id
    variables(:one).update_columns(dataset_version_id: other_version.id)

    dataset.update_columns(current_files_count: 0, current_files_size: 0, current_variables_count: 0)
    dataset.recompute_cached_stats!

    assert_equal expected_files.count, dataset.reload.current_files_count
    assert_equal expected_files.sum(:file_size), dataset.current_files_size
    assert_equal dataset.current_variables.count, dataset.current_variables_count
    assert_equal dataset.variables.where(dataset_version_id: dataset.dataset_version_id).count, dataset.current_variables_count
  end

  test "recompute_cached_stats! is zero for a dataset without files or variables" do
    dataset = datasets(:released)
    dataset.dataset_files.update_all(deleted: true)
    dataset.variables.update_all(dataset_version_id: nil)
    dataset.update_columns(dataset_version_id: dataset_versions(:released_two).id)
    dataset.update_columns(current_files_count: 5, current_files_size: 5, current_variables_count: 5)
    dataset.recompute_cached_stats!
    assert_equal [0, 0, 0], dataset.reload.slice(:current_files_count, :current_files_size, :current_variables_count).values
  end

  test "syncing files refreshes the cached stats" do
    dataset = datasets(:released)
    dataset.update_columns(current_files_count: 0, current_files_size: 0, current_variables_count: 0)
    dataset.stub(:lock_folder!, nil) do
      dataset.stub(:prune_existing_dataset_files, nil) do
        dataset.stub(:generate_new_files_in_folder, nil) do
          dataset.generate_new_files_in_folder_with_lock("")
        end
      end
    end
    assert_equal dataset.dataset_files.current.where(is_file: true).count, dataset.reload.current_files_count
    assert_operator dataset.current_files_count, :>, 0
  end

  test "role_users_by_dataset matches the per-dataset role queries" do
    datasets = Dataset.current.order(:release_date, :name).to_a
    users = User.current.to_a
    # Add roles through each source (dataset users and organization members) and
    # a deleted user, who must be excluded.
    datasets.first(3).each_with_index do |dataset, index|
      DatasetUser.where(dataset: dataset, user: users[index]).first_or_create!(role: %w(reviewer editor viewer)[index], approved: true)
    end
    users.last.update_columns(deleted: true)

    role_users = Dataset.role_users_by_dataset(datasets)
    nonempty = 0
    datasets.each do |dataset|
      %i(reviewers editors viewers).each do |role|
        expected = dataset.public_send(role).order(:full_name)
        assert_equal expected.map(&:id).sort, role_users[dataset.id][role].map(&:id).sort,
                     "#{role} differ for #{dataset.slug}"
        assert_equal expected.map(&:full_name), role_users[dataset.id][role].map(&:full_name),
                     "#{role} order differs for #{dataset.slug}"
        nonempty += 1 if expected.any?
      end
    end
    assert_operator nonempty, :>, 3
    assert_not_includes role_users.values.flat_map(&:values).flatten, users.last
  end

  test "role_users_by_dataset uses a constant number of queries" do
    datasets = Dataset.current.to_a
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries << payload[:sql] unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    Dataset.role_users_by_dataset(datasets)
    ActiveSupport::Notifications.unsubscribe(subscriber)
    assert_operator queries.size, :<=, 4, queries.join("\n")
  end
end
