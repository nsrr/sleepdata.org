# frozen_string_literal: true

require "test_helper"

# Tests for admin controller
class AdminControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
    @regular = users(:regular)
  end

  test "should get roles for admin" do
    login(@admin)
    get admin_roles_url
    assert_response :success
  end

  test "should not get roles for regular user" do
    login(@regular)
    get admin_roles_url
    assert_redirected_to root_url
  end

  test "should not get roles for public user" do
    get admin_roles_url
    assert_redirected_to new_user_session_url
  end

  test "roles query count does not grow with the number of datasets" do
    count_queries = lambda do
      queries = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
      end
      get admin_roles_url
      assert_response :success
      ActiveSupport::Notifications.unsubscribe(subscriber)
      queries
    end
    login(@admin)
    baseline = count_queries.call
    5.times do |i|
      Dataset.create!(user: users(:admin), organization: organizations(:one), name: "Extra #{i}", slug: "extra-#{i}", description: "Extra")
    end
    assert_equal baseline, count_queries.call
  end

  test "should show dataset roles for admin" do
    dataset = datasets(:released)
    DatasetUser.create!(dataset: dataset, user: users(:regular), role: "reviewer", approved: true)
    login(@admin)
    get admin_roles_url
    assert_response :success
    row = css_select("tr").find { |tr| tr.at_css("a[href='#{collaborators_dataset_path(dataset)}']") }
    assert_includes row.css("td")[1].css("span").map { |span| span["title"] }, users(:regular).username
  end

  test "should get stats for admin" do
    login(@admin)
    get admin_stats_url
    assert_response :success
  end

  test "should show cached download totals on stats" do
    dataset = datasets(:released)
    dataset.update_columns(download_files_count: 1234, download_files_size: 3.megabytes)
    login(@admin)
    get admin_stats_url
    assert_response :success
    assert_select "tr", text: /#{dataset.slug}.*1,234 files.*3 MB/m
  end

  test "should count approved regular members per dataset on stats" do
    dataset = datasets(:released)
    expected = dataset.agreements.regular_members.where(status: "approved").group(:user_id).count.count
    assert_operator expected, :>, 0
    login(@admin)
    get admin_stats_url
    assert_response :success
    row = css_select("tr").find { |tr| tr.at_css("a[href='#{dataset_path(dataset)}']") && tr.css("td").size == 2 }
    assert_equal expected.to_s, row.css("td").last.text.strip
  end

  test "stats query count does not grow with the number of datasets" do
    count_queries = lambda do
      queries = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
      end
      get admin_stats_url
      assert_response :success
      ActiveSupport::Notifications.unsubscribe(subscriber)
      queries
    end
    login(@admin)
    baseline = count_queries.call
    5.times do |i|
      Dataset.create!(user: users(:admin), organization: organizations(:one), name: "Extra #{i}", slug: "extra-#{i}", description: "Extra")
    end
    assert_equal baseline, count_queries.call
  end

  test "should not get stats for regular user" do
    login(@regular)
    get admin_stats_url
    assert_redirected_to root_url
  end

  test "should not get stats for public user" do
    get admin_stats_url
    assert_redirected_to new_user_session_url
  end

  test "should get sync for admin" do
    login(@admin)
    get admin_sync_url
    assert_response :success
  end

  test "should not get sync for regular user" do
    login(@regular)
    get admin_sync_url
    assert_redirected_to root_url
  end

  test "should not get sync for public user" do
    get admin_sync_url
    assert_redirected_to new_user_session_url
  end

  test "should get agreement reports for admin" do
    login(@admin)
    get admin_agreement_reports_url
    assert_response :success
  end

  test "agreement reports counts match per cell queries" do
    login(@admin)
    get admin_agreement_reports_url
    assert_response :success
    agreements = Agreement.current.regular_members
    assert_equal agreements.group(:status).count, assigns(:status_counts)
    tags = Tag.review_tags.order(:name).to_a
    assert_operator tags.size, :>, 1
    nonzero = 0
    tags.each do |tag|
      assert_equal agreements.with_tag(tag.id).count, assigns(:tag_totals)[tag.id], "total differs for #{tag.name}"
      DataRequest::STATUS.each do |_label, status|
        expected = agreements.where(status: status).with_tag(tag).count
        nonzero += 1 if expected.positive?
        assert_equal expected, assigns(:tag_status_counts)[[tag.id, status]].to_i, "#{tag.name} #{status} differs"
      end
    end
    assert_operator nonzero, :>, 0
  end

  test "agreement reports query count does not grow with the number of tags" do
    count_queries = lambda do
      queries = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
      end
      get admin_agreement_reports_url
      assert_response :success
      ActiveSupport::Notifications.unsubscribe(subscriber)
      queries
    end
    login(@admin)
    baseline = count_queries.call
    5.times { |i| Tag.create!(name: "Extra tag #{i}", tag_type: "agreement", user: @admin, color: "#000000") }
    assert_equal baseline, count_queries.call
  end

  test "should not get agreement reports for non admin" do
    get admin_agreement_reports_url
    assert_redirected_to new_user_session_url
  end

  test "should get downloads by month for admin" do
    login(@admin)
    get admin_downloads_by_month_url
    assert_response :success
  end

  test "should not get downloads by month for non admin" do
    get admin_downloads_by_month_url
    assert_redirected_to new_user_session_url
  end

  test "should get downloads by quarter for admin" do
    login(@admin)
    get admin_downloads_by_quarter_url
    assert_response :success
  end

  test "should not get downloads by quarter for non admin" do
    get admin_downloads_by_quarter_url
    assert_redirected_to new_user_session_url
  end

  test "should get spam report as admin" do
    login(@admin)
    get admin_spam_report_url
    assert_response :success
  end

  test "should get spam inbox as admin" do
    login(@admin)
    get admin_spam_inbox_url
    assert_response :success
  end

  test "should empty spam as admin" do
    login(@admin)
    post admin_empty_spam_url
    assert_equal 0, User.current.where(shadow_banned: true).count
    assert_equal 0, Topic.current.where(user: User.current.where(shadow_banned: true)).count
    assert_redirected_to admin_spam_inbox_url
  end

  test "should destroy spammer as admin" do
    login(@admin)
    assert_difference("User.where(spammer: true).count") do
      post admin_destroy_spammer_url(users(:shadow_banned), format: "js")
    end
    assert_response :success
  end

  test "should unspamban user as admin" do
    login(@admin)
    assert_difference("User.where(spammer: nil).count", -1) do
      post admin_unspamban_url(users(:shadow_banned))
    end
    assert_equal "Member marked as not a spammer. You may still need to unshadow ban them.", flash[:notice]
    assert_redirected_to admin_spam_inbox_url
  end

  test "should get profile review as admin" do
    login(@admin)
    get admin_profile_review_url
    assert_response :success
  end

  test "should approve profile as admin" do
    login(@admin)
    assert_difference("User.where(profile_reviewed: true).count") do
      post admin_submit_profile_review_url(user_id: users(:regular), approved: "1")
    end
    assert_redirected_to admin_profile_review_url
  end

  test "should remove spammer profile as admin" do
    login(@admin)
    assert_difference("User.where(spammer: true).count") do
      post admin_submit_profile_review_url(user_id: users(:new_spammer), spammer: "1")
    end
    assert_redirected_to admin_profile_review_url
  end

  test "should get searches as admin" do
    login(@admin)
    get admin_searches_url
    assert_response :success
  end
end
