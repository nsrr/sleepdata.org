# frozen_string_literal: true

require "test_helper"

# Tests the batched reading state used by the forum index against the
# per-topic model methods it replaces.
class TopicsHelperTest < ActionView::TestCase
  attr_accessor :current_user

  setup do
    @topic = topics(:one)
    @regular = users(:regular)
    @shadow_banned = users(:shadow_banned)
    build_reply_edge_cases
  end

  # Exactly one full page of root replies in one topic, so the reply by a shadow
  # banned user is the one that adds a second page (for users who can see it).
  # Also includes replies that must be handled differently: deleted and nested.
  def build_reply_edge_cases
    @created = []
    (Reply::REPLIES_PER_PAGE - @topic.replies.where(reply_id: nil).count).times do |i|
      @created << Reply.create!(topic: @topic, user: @regular, description: "Root reply #{i}")
    end
    @created << Reply.create!(topic: @topic, user: @shadow_banned, description: "Shadow banned reply")
    @created << Reply.create!(topic: @topic, user: @regular, reply_id: @created.first.id, description: "Nested reply")
    @created[3].update_columns(deleted: true)
    # Reading positions: none, in the middle, at the end, and unset (NULL).
    roots = @topic.replies.where(reply_id: nil).order(:id).pluck(:id)
    positions = [roots.first, roots[roots.size / 2], roots.last, nil]
    TopicUser.where(topic: Topic.all).delete_all
    User.current.each_with_index do |user, index|
      next if index % 5 == 0 # Some users never started reading

      Topic.all.each do |topic|
        TopicUser.create!(topic: topic, user: user, current_reply_read_id: positions[(index + topic.id) % positions.size])
      end
    end
  end

  def reading_state_from_models(topic, user)
    {
      started: topic.started_reading?(user),
      unread: topic.unread_replies(user),
      next_reply: topic.next_unread_reply(user),
      last_page: topic.last_page(user)
    }
  end

  def reading_state_from_helpers(topic)
    {
      started: topic_started_reading?(topic),
      unread: topic_unread_replies(topic),
      next_reply: topic_next_unread_reply(topic),
      last_page: topic_last_page(topic)
    }
  end

  test "preloaded reading state matches per-topic queries for every user and topic" do
    topics = Topic.current.to_a
    outcomes = Hash.new(0)
    (User.current.to_a + [nil]).each do |user|
      @current_user = user
      preload_topic_reading(topics)
      topics.each do |topic|
        actual = reading_state_from_helpers(topic)
        assert_equal reading_state_from_models(topic, user), actual,
                     "reading state differs for user #{user&.id.inspect}, topic #{topic.id}"
        outcomes[:unread] += 1 if actual[:unread].positive?
        outcomes[:read] += 1 if actual[:started] && actual[:unread].zero?
        outcomes[:not_started] += 1 unless actual[:started]
        outcomes[:multiple_pages] += 1 if actual[:last_page] > 1
      end
    end
    # Guard against a vacuous comparison.
    assert_equal %i(multiple_pages not_started read unread), outcomes.keys.sort, outcomes.inspect
  end

  test "reading state falls back to per-topic queries without preloading" do
    @current_user = @regular
    assert_equal reading_state_from_models(@topic, @regular), reading_state_from_helpers(@topic)
  end

  test "preload_topic_reading uses a constant number of queries" do
    @current_user = @regular
    topics = Topic.current.to_a
    assert_operator topics.size, :>, 3
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries << payload[:sql] unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    preload_topic_reading(topics)
    topics.each { |topic| reading_state_from_helpers(topic) }
    ActiveSupport::Notifications.unsubscribe(subscriber)
    assert_operator queries.size, :<=, 4, queries.join("\n")
  end
end
