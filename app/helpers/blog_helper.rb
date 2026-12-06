# frozen_string_literal: true

# Helps display blog posts.
module BlogHelper
  # Number of replies (including replies hidden from members, excluding deleted
  # replies) shown with a blog post. The blog index loads these for all posts on
  # the page at once; other pages fall back to counting for the single post.
  def broadcast_replies_count(broadcast)
    @broadcast_replies_counts&.fetch(broadcast.id, 0) || broadcast.replies.where(deleted: false).count
  end

  def preload_broadcast_replies_counts(broadcasts)
    ids = broadcasts.map(&:id)
    @broadcast_replies_counts = Reply.where(broadcast_id: ids, deleted: false).group(:broadcast_id).count
    ids.each { |id| @broadcast_replies_counts[id] ||= 0 }
  end
end
