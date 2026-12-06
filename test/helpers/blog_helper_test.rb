# frozen_string_literal: true

require "test_helper"

class BlogHelperTest < ActionView::TestCase
  setup do
    @published = broadcasts(:published)
    @featured = broadcasts(:featured)
    @existing = legacy_count(@published)
    # Replies that count (including one by a shadow banned user) and one that does not.
    Reply.create!(broadcast: @published, user: users(:regular), description: "First")
    Reply.create!(broadcast: @published, user: users(:shadow_banned), description: "Shadow banned")
    Reply.create!(broadcast: @published, user: users(:regular), description: "Deleted").update_columns(deleted: true)
  end

  def legacy_count(broadcast)
    broadcast.replies.where(deleted: false).count
  end

  test "broadcast_replies_count counts non deleted replies without preloading" do
    assert_equal legacy_count(@published), broadcast_replies_count(@published)
    assert_equal @existing + 2, broadcast_replies_count(@published)
    assert_equal legacy_count(@featured), broadcast_replies_count(@featured)
  end

  test "preloaded counts match the per post counts" do
    broadcasts = Broadcast.current.to_a
    preload_broadcast_replies_counts(broadcasts)
    broadcasts.each do |broadcast|
      assert_equal legacy_count(broadcast), broadcast_replies_count(broadcast), "count differs for #{broadcast.slug}"
    end
    assert_equal @existing + 2, broadcast_replies_count(@published)
    assert_equal 0, broadcast_replies_count(broadcasts.find { |b| b.replies.empty? })
  end

  test "preloading uses a single query" do
    broadcasts = Broadcast.current.to_a
    queries = 0
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    preload_broadcast_replies_counts(broadcasts)
    broadcasts.each { |broadcast| broadcast_replies_count(broadcast) }
    ActiveSupport::Notifications.unsubscribe(subscriber)
    assert_equal 1, queries
  end
end
