# frozen_string_literal: true

require "test_helper"

# Test to make sure blog is publicly accessible
class BlogControllerTest < ActionDispatch::IntegrationTest
  setup do
    @community_manager = users(:community_manager)
  end

  test "should get blog" do
    get blog_url
    assert_response :success
  end

  test "blog query count does not grow with the number of posts" do
    count_queries = lambda do
      queries = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
      end
      get blog_url
      assert_response :success
      ActiveSupport::Notifications.unsubscribe(subscriber)
      queries
    end
    create_post = lambda do |i|
      Broadcast.create!(
        user: users(:community_manager), category: categories(:one), title: "Extra post #{i}", slug: "extra-post-#{i}",
        description: "Extra post", publish_date: Time.zone.today - i.days, published: true
      )
    end
    # The fixtures have no posts that appear on the blog, so start with one.
    create_post.call(0)
    baseline = count_queries.call
    (1..5).each { |i| create_post.call(i) }
    assert_equal baseline, count_queries.call
  end

  test "should get blog atom feed" do
    get blog_url(format: "atom")
    assert_response :success
  end

  test "should show published blog" do
    get blog_slug_url(broadcasts(:published).slug)
    assert_response :success
  end

  test "should not show draft blog" do
    get blog_slug_url(broadcasts(:draft).slug)
    assert_redirected_to blog_url
  end

  test "should show draft blog to community manager" do
    login(@community_manager)
    get blog_slug_url(broadcasts(:draft).slug)
    assert_response :success
  end

  test "should get published blog cover" do
    get blog_cover_url(broadcasts(:published).slug)
    assert_equal File.binread(assigns(:broadcast).cover.path), response.body
  end
end
