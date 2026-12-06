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

  test "preloaded vote, unread state, and editable state match the per reply queries" do
    reply = replies(:one)
    user = users(:regular)
    ReplyUser.create!(reply: reply, topic: reply.topic, user: user, vote: -1)
    TopicUser.where(topic: reply.topic, user: user).first_or_create!(current_reply_read_id: 0, last_reply_read_id: 0)
    fresh = Reply.find(reply.id)
    expected = [fresh.vote(user), fresh.unread?(user), fresh.editable_by?(user), fresh.vote(nil)]
    assert_equal false, expected.first

    preloaded = Reply.find(reply.id)
    preloaded.preload_vote!(user.id, preloaded.reply_users.find_by(user: user))
    preloaded.preload_vote!(nil, nil)
    preloaded.preload_topic_user!(user.id, reply.topic.topic_users.find_by(user: user))
    preloaded.preload_editable!(user.id, user.editable_replies.where(id: reply.id).count == 1)
    queries = 0
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    actual = [preloaded.vote(user), preloaded.unread?(user), preloaded.editable_by?(user), preloaded.vote(nil)]
    ActiveSupport::Notifications.unsubscribe(subscriber)
    assert_equal expected, actual
    # Only the topic lookup for unread? may query (the association is not loaded here).
    assert_operator queries, :<=, 1
  end

  test "preloaded state is keyed by viewer" do
    reply = replies(:one)
    ReplyUser.create!(reply: reply, topic: reply.topic, user: users(:regular), vote: 1)
    reply.preload_vote!(users(:regular2).id, nil)
    assert_nil reply.vote(users(:regular2))
    assert_equal true, reply.vote(users(:regular)), "a viewer without preloaded state falls back to a query"
  end
end
