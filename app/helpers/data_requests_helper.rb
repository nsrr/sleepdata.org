# frozen_string_literal: true

# Helps name data requests and display data request status.
module DataRequestsHelper
  # Global notice (markdown) shown to every user on the page that precedes the
  # data request. Edit config/data_request_notice.md to change it. Returns nil
  # when the file is missing or blank, in which case no notice is shown.
  def data_request_notice
    path = data_request_notice_path
    return unless File.file?(path)

    text = File.read(path).strip
    simple_markdown(text) if text.present?
  end

  def data_request_notice_path
    Rails.root.join("config", "data_request_notice.md")
  end

  def name_of_datasets(data_request)
    slugs = data_request.datasets.order(:slug).pluck(:slug)
    case slugs.count
    when 0
      badge("-", badge_class: "badge-secondary")
    when 1, 2, 3
      safe_join(slugs.collect { |slug| badge(slug) }, " ")
    else
      many_badges(slugs)
    end
  end

  def many_badges(slugs)
    safe_join(
      [
        badge(slugs.first),
        badge(slugs.second),
        and_badges(slugs[2..-1])
      ],
      " "
    )
  end

  def and_badges(slugs)
    count = slugs.count
    safe_join(
      [
        content_tag(:small, "and"),
        badge(
          "#{count} more",
          badge_class: "badge-secondary",
          tooltip: slugs.join(", ")
        )
      ],
      " "
    )
  end

  def badge(slug, badge_class: "badge-dark", tooltip: nil)
    content_tag(
      :span,
      slug,
      class: "badge #{badge_class}",
      rel: "tooltip",
      data: { title: tooltip, container: "body", placement: "top" }
    )
  end

  def status_helper(data_request)
    content_tag(
      :span, data_request.smart_status,
      class: "badge badge-#{status_hash[data_request.smart_status]}"
    )
  end

  def short_status_helper(data_request)
    content_tag(
      :span, data_request.smart_status_short,
      class: "badge badge-#{status_hash[data_request.smart_status]}"
    )
  end

  def status_hash
    {
      "started" => "warning",
      "submitted" => "primary",
      "approved" => "success",
      "resubmit" => "danger",
      "expired" => "light",
      "closed" => "danger"
    }
  end
end
