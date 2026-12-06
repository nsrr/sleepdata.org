# frozen_string_literal: true

require "test_helper"

# Unit tests for reply methods.
class ReplyTest < ActiveSupport::TestCase
  test "rank sums votes" do
    reply = replies(:one)
    ReplyUser.create!(reply: reply, topic: reply.topic, user: users(:regular), vote: -1)
    assert_equal reply.reply_users.sum(:vote), Reply.find(reply.id).rank
  end

  test "rank from the points scope matches the votes without querying" do
    reply = replies(:one)
    ReplyUser.create!(reply: reply, topic: reply.topic, user: users(:regular), vote: 1)
    expected = reply.reply_users.sum(:vote)
    assert_not_equal 0, expected
    scoped = Reply.points.find(reply.id)
    queries = 0
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    assert_equal expected, scoped.rank
    ActiveSupport::Notifications.unsubscribe(subscriber)
    assert_equal 0, queries
  end

  test "rank is zero for a reply without votes" do
    reply = Reply.create!(topic: topics(:one), user: users(:regular), description: "No votes yet")
    assert_equal 0, reply.rank
    assert_equal 0, Reply.points.find(reply.id).rank
  end

  test "points scope ranks match per reply votes for all replies" do
    Reply.points.each do |reply|
      assert_equal reply.reply_users.sum(:vote), reply.rank, "rank differs for reply #{reply.id}"
    end
  end
end
