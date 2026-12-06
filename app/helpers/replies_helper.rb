# frozen_string_literal: true

# Loads the replies shown on a topic or blog post (which can be nested) with a
# fixed number of queries per level of replies, instead of several queries for
# every reply, and answers the per reply questions the views ask from memory.
module RepliesHelper
  # Call before rendering `replies/index` with the replies on the current page.
  # Loads every nested reply under them, their authors, vote totals, the
  # viewer's votes, read state, and which replies the viewer can edit.
  def preload_reply_tree(parent, root_replies)
    roots = root_replies.to_a
    @reply_children = {}
    all_replies = roots.dup
    level = roots
    while level.any?
      children = parent.replies.where(reply_id: level.map(&:id)).to_a
      children.group_by(&:reply_id).each { |reply_id, replies| @reply_children[reply_id] = replies }
      all_replies.concat(children)
      level = children
    end
    @reply_tree_ids = all_replies.map(&:id).to_set
    @reply_parent_first_id = parent.replies.first&.id

    ActiveRecord::Associations::Preloader.new.preload(all_replies, :user)
    parent_association = parent.is_a?(Topic) ? :topic : :broadcast
    all_replies.each { |reply| reply.association(parent_association).target = parent }
    preload_reply_votes(parent, all_replies)
  end

  # Replies to a reply visible to the current user, in display order: an array
  # when preloaded with #preload_reply_tree, otherwise a relation.
  #
  # Note: `parent.replies` is already ordered by id, so the extra
  # `order(id: :desc)` for `sort_by=new` is appended after it and has no effect;
  # replies to a reply are always listed oldest first. The preloaded path keeps
  # that existing behavior.
  def reply_children(reply)
    unless @reply_tree_ids&.include?(reply.id)
      scope = reply.parent.replies.where(reply_id: reply.id)
      scope = scope.shadow_banned(current_user ? current_user.id : nil) unless current_user&.admin?
      return scope.order(params[:sort_by] == "new" ? { id: :desc } : :id)
    end

    children = @reply_children[reply.id] || []
    return children if current_user&.admin?

    viewer_id = current_user&.id
    children.select { |child| !child.user.shadow_banned || child.user_id == viewer_id }
  end

  def first_reply_of_parent?(reply)
    return @reply_parent_first_id == reply.id if @reply_tree_ids&.include?(reply.id)

    reply.parent.replies.first == reply
  end

  private

  def preload_reply_votes(parent, all_replies)
    ids = all_replies.map(&:id)
    unless all_replies.first.nil? || all_replies.first.has_attribute?(:points)
      totals = ReplyUser.where(reply_id: ids).group(:reply_id).sum(:vote)
      all_replies.each { |reply| reply.preload_rank!(totals[reply.id].to_i) }
    end
    viewer_id = current_user&.id
    votes = ReplyUser.where(reply_id: ids, user_id: viewer_id).order(:id).to_a.uniq(&:reply_id).index_by(&:reply_id)
    all_replies.each { |reply| reply.preload_vote!(viewer_id, votes[reply.id]) }
    return unless current_user

    topic_user = parent.topic_users.find_by(user: current_user) if parent.respond_to?(:topic_users)
    editable_ids = current_user.editable_replies.where(id: ids).pluck(:id).to_set
    all_replies.each do |reply|
      reply.preload_topic_user!(viewer_id, topic_user) if parent.respond_to?(:topic_users)
      reply.preload_editable!(viewer_id, editable_ids.include?(reply.id))
    end
  end
end
