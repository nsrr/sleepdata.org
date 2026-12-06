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

  # Dataset slugs for many data requests in one query, ordered by slug, for the
  # data request list (used by #name_of_datasets).
  def preload_dataset_slugs(data_requests)
    ids = data_requests.map(&:id)
    rows = Dataset.current.joins(:requests).where(requests: { agreement_id: ids })
                  .order(:slug).pluck("requests.agreement_id", :slug)
    @dataset_slugs_by_data_request = rows.group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
    ids.each { |id| @dataset_slugs_by_data_request[id] ||= [] }
  end

  # Specific purpose responses and supporting documents for many data requests in
  # two queries, for the data request list (used by #description_responses and
  # #supporting_documents_for).
  def preload_data_request_details(data_requests)
    ids = data_requests.map(&:id)
    final_legal_document_ids = data_requests.map(&:final_legal_document_id).compact.uniq
    responses = AgreementVariable.joins(:final_legal_document_variable)
                                 .merge(FinalLegalDocumentVariable.where(final_legal_document_id: final_legal_document_ids, variable_type: "text", name: "specific_purpose"))
                                 .where(agreement_id: ids).where.not(value: [nil, ""])
                                 .includes(:final_legal_document_variable).order(:id)
    final_legal_document_by_data_request = data_requests.to_h { |data_request| [data_request.id, data_request.final_legal_document_id] }
    @description_responses_by_data_request = ids.index_with { [] }
    responses.each do |response|
      next unless response.final_legal_document_variable.final_legal_document_id == final_legal_document_by_data_request[response.agreement_id]
      @description_responses_by_data_request[response.agreement_id] << response
    end
    @supporting_documents_by_data_request = ids.index_with { [] }
    SupportingDocument.where(data_request_id: ids).order("lower(document)").each do |supporting_document|
      @supporting_documents_by_data_request[supporting_document.data_request_id] << supporting_document
    end
  end

  def description_responses(data_request)
    @description_responses_by_data_request&.fetch(data_request.id, nil) || \
      data_request.agreement_variables.joins(:final_legal_document_variable).merge(
        FinalLegalDocumentVariable.where(final_legal_document: data_request.final_legal_document, variable_type: "text", name: "specific_purpose")
      ).where.not(value: [nil, ""])
  end

  def supporting_documents_for(data_request)
    @supporting_documents_by_data_request&.fetch(data_request.id, nil) || data_request.supporting_documents.order("lower(document)")
  end

  def name_of_datasets(data_request)
    slugs = @dataset_slugs_by_data_request&.fetch(data_request.id, nil) || data_request.datasets.order(:slug).pluck(:slug)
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
