# frozen_string_literal: true

require "test_helper"

# Tests to assure that admins can review blog post and forum topic replies.
class Admin::RepliesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
  end

  test "should get index" do
    login(@admin)
    get admin_replies_url
    assert_response :success
  end

  test "should show reply points on index" do
    reply = replies(:one)
    ReplyUser.create!(reply: reply, topic: reply.topic, user: users(:regular), vote: 1)
    login(@admin)
    get admin_replies_url
    assert_response :success
    row = css_select("tr").find { |tr| tr.at_css("a[href='#{reply_path(reply)}']") }
    assert_equal "+#{reply.reply_users.sum(:vote)}", row.css("td")[1].text.strip
  end

  test "index query count does not grow with the number of replies" do
    count_queries = lambda do
      queries = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
      end
      get admin_replies_url
      assert_response :success
      ActiveSupport::Notifications.unsubscribe(subscriber)
      queries
    end
    login(@admin)
    baseline = count_queries.call
    topics = Topic.current.to_a
    users = User.current.limit(5).to_a
    10.times do |i|
      Reply.create!(topic: topics[i % topics.size], user: users[i % users.size], description: "Extra reply #{i}")
    end
    assert_equal baseline, count_queries.call
  end
end
