# frozen_string_literal: true

require "test_helper"

# Tests that preloading a reply tree renders exactly what the per reply queries
# render, for different viewers, with far fewer queries.
class RepliesHelperTest < ActionView::TestCase
  attr_accessor :current_user

  setup do
    @topic = topics(:one)
    @author = @topic.user
    @regular = users(:regular)
    @shadow_banned = users(:shadow_banned)
    @admin = users(:admin)
    build_reply_tree
  end

  # Nested replies three levels deep with deleted replies, a reply by a shadow
  # banned user, votes up and down, and read positions.
  def build_reply_tree
    @roots = (1..3).map { |i| Reply.create!(topic: @topic, user: users(:regular2), description: "Root #{i}") }
    @level_one = Reply.create!(topic: @topic, user: @regular, reply_id: @roots.first.id, description: "Child of first root")
    @level_one_shadow = Reply.create!(topic: @topic, user: @shadow_banned, reply_id: @roots.first.id, description: "Shadow banned child")
    @level_two = Reply.create!(topic: @topic, user: @author, reply_id: @level_one.id, description: "Grandchild")
    @level_three = Reply.create!(topic: @topic, user: users(:regular3), reply_id: @level_two.id, description: "Great grandchild")
    @deleted_leaf = Reply.create!(topic: @topic, user: @regular, reply_id: @roots.second.id, description: "Deleted leaf")
    @deleted_leaf.update_columns(deleted: true)
    @deleted_parent = Reply.create!(topic: @topic, user: @regular, reply_id: @roots.third.id, description: "Deleted with child")
    Reply.create!(topic: @topic, user: users(:regular2), reply_id: @deleted_parent.id, description: "Child of deleted")
    @deleted_parent.update_columns(deleted: true)
    [@roots.first, @level_one, @level_two].each_with_index do |reply, index|
      ReplyUser.create!(reply: reply, topic: @topic, user: @regular, vote: index.even? ? 1 : -1)
      ReplyUser.create!(reply: reply, topic: @topic, user: @admin, vote: 1)
    end
    TopicUser.where(topic: @topic, user: @regular).first_or_create!(current_reply_read_id: @level_one.id)
  end

  def viewers
    { "guest" => nil, "regular" => @regular, "admin" => @admin, "shadow banned" => @shadow_banned, "topic author" => @author }
  end

  # Renders in the view context (where the partials and their helpers run).
  def render_tree(user, preload:)
    view.define_singleton_method(:current_user) { user }
    %i(@reply_tree_ids @reply_children @reply_parent_first_id).each { |name| view.instance_variable_set(name, nil) }
    roots = @topic.replies.includes(:topic).where(reply_id: nil).to_a
    view.preload_reply_tree(@topic, roots) if preload
    view.instance_variable_set(:@replies, roots)
    render partial: "replies/index", locals: { parent: @topic }
  end

  def count_queries
    queries = 0
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    result = yield
    ActiveSupport::Notifications.unsubscribe(subscriber)
    [result, queries]
  end

  test "preloaded reply tree renders the same html as per reply queries for every viewer" do
    viewers.each do |name, user|
      expected = render_tree(user, preload: false)
      actual = render_tree(user, preload: true)
      assert expected.include?("Great grandchild"), "#{name}: expected the whole tree to render"
      assert expected == actual, "html differs for #{name}"
    end
  end

  test "reply visibility differs by viewer as before" do
    guest_html = render_tree(nil, preload: true)
    admin_html = render_tree(@admin, preload: true)
    # Replies by shadow banned users are only shown to admins.
    assert_not guest_html.include?("Shadow banned child"), "guests should not see shadow banned replies"
    assert admin_html.include?("Shadow banned child"), "admins should see shadow banned replies"
    assert_not render_tree(@shadow_banned, preload: true).include?("Shadow banned child")
    # Replies under a deleted reply are still shown.
    assert guest_html.include?("Child of deleted"), "children of deleted replies should be shown"
  end

  test "preloading reduces the queries needed to render the tree" do
    viewers.each do |name, user|
      (_, without) = count_queries { render_tree(user, preload: false) }
      (_, with) = count_queries { render_tree(user, preload: true) }
      assert_operator with, :<, without / 2, "#{name}: #{with} queries preloaded vs #{without}"
    end
  end

  test "queries do not grow with the number of replies" do
    (_, baseline) = count_queries { render_tree(@regular, preload: true) }
    5.times do |i|
      root = Reply.create!(topic: @topic, user: users(:regular2), description: "More root #{i}")
      Reply.create!(topic: @topic, user: users(:regular3), reply_id: root.id, description: "More child #{i}")
    end
    (_, with_more) = count_queries { render_tree(@regular, preload: true) }
    assert_equal baseline, with_more
  end

  test "reply_children falls back to a filtered relation when not preloaded" do
    @current_user = nil
    @reply_tree_ids = nil
    children = reply_children(@roots.first.reload)
    assert_kind_of ActiveRecord::Relation, children
    assert_equal [@level_one.id], children.map(&:id)
    @current_user = @admin
    assert_equal [@level_one.id, @level_one_shadow.id], reply_children(@roots.first.reload).map(&:id)
  end

  test "first_reply_of_parent? matches the first reply" do
    first = @topic.replies.first
    other = @roots.first
    assert first_reply_of_parent?(first)
    assert_not first_reply_of_parent?(other)
    preload_reply_tree(@topic, @topic.replies.where(reply_id: nil).to_a)
    assert first_reply_of_parent?(first)
    assert_not first_reply_of_parent?(other)
  end
end
