# frozen_string_literal: true

require "test_helper"

class DataRequestsHelperTest < ActionView::TestCase
  include MarkdownHelper

  def with_notice_file(content)
    path = Rails.root.join("tmp", "data_request_notice_test.md")
    File.write(path, content) unless content.nil?
    define_singleton_method(:data_request_notice_path) { path }
    yield
  ensure
    File.delete(path) if File.exist?(path)
  end

  test "data_request_notice renders the global notice file as markdown" do
    notice = data_request_notice
    assert_includes notice, "Countries of Concern"
    assert_includes notice, "<strong>NOTICE:</strong>"
    assert_includes notice, "28 CFR Part 202"
  end

  test "data_request_notice renders edited markdown" do
    with_notice_file("**Heads up**\n\n- Check your *signature*") do
      assert_includes data_request_notice, "<strong>Heads up</strong>"
      assert_includes data_request_notice, "<li>Check your <em>signature</em></li>"
    end
  end

  test "data_request_notice is nil for a blank or missing file" do
    with_notice_file("  \n") { assert_nil data_request_notice }
    with_notice_file(nil) { assert_nil data_request_notice }
  end

  test "preloaded dataset slugs match the per data request lookup" do
    data_requests = DataRequest.current.to_a
    expected = data_requests.to_h { |data_request| [data_request.id, data_request.datasets.order(:slug).pluck(:slug)] }
    assert expected.values.any?(&:present?)
    preload_dataset_slugs(data_requests)
    data_requests.each do |data_request|
      assert_equal expected[data_request.id], @dataset_slugs_by_data_request[data_request.id]
      assert_equal name_of_datasets(data_request), name_of_datasets_without_preload(data_request)
    end
  end

  def name_of_datasets_without_preload(data_request)
    saved = @dataset_slugs_by_data_request
    @dataset_slugs_by_data_request = nil
    name_of_datasets(data_request)
  ensure
    @dataset_slugs_by_data_request = saved
  end

  test "preload_dataset_slugs uses one query" do
    data_requests = DataRequest.current.to_a
    queries = 0
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    preload_dataset_slugs(data_requests)
    data_requests.each { |data_request| name_of_datasets(data_request) }
    ActiveSupport::Notifications.unsubscribe(subscriber)
    assert_equal 1, queries
  end

  test "preloaded request details match the per data request queries" do
    final_legal_document = final_legal_documents(:one)
    specific_purpose = final_legal_document_variables(:specific_purpose)
    data_request = data_requests(:completed)
    # An empty response must not be listed, and a response for a variable on
    # another legal document must not be listed.
    other_variable = FinalLegalDocumentVariable.create!(
      final_legal_document: final_legal_documents(:two), name: "specific_purpose", variable_type: "text", position: 1
    )
    data_request.agreement_variables.create!(final_legal_document_variable: other_variable, value: "Other document")
    SupportingDocument.create!(data_request: data_request, document: fixture_file_upload("../../support/images/rails.png"))
    SupportingDocument.create!(data_request: data_request, document: fixture_file_upload("../../support/images/rails.png"))
    data_requests = DataRequest.current.where.not(final_legal_document_id: nil).to_a
    expected_responses = data_requests.to_h { |dr| [dr.id, description_responses(dr).to_a.map(&:id)] }
    expected_documents = data_requests.to_h { |dr| [dr.id, supporting_documents_for(dr).to_a.map(&:id)] }
    assert expected_responses.values.any?(&:present?)
    assert expected_documents.values.any?(&:present?)
    assert_includes expected_responses[data_request.id], data_request.agreement_variables.find_by(final_legal_document_variable: specific_purpose).id
    assert_not_includes expected_responses[data_request.id], data_request.agreement_variables.find_by(final_legal_document_variable: other_variable).id

    preload_data_request_details(data_requests)
    data_requests.each do |dr|
      assert_equal expected_responses[dr.id], description_responses(dr).map(&:id), "responses differ for #{dr.id}"
      assert_equal expected_documents[dr.id], supporting_documents_for(dr).map(&:id), "documents differ for #{dr.id}"
    end
  end

  test "preload_data_request_details uses a constant number of queries" do
    data_requests = DataRequest.current.where.not(final_legal_document_id: nil).to_a
    queries = 0
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    preload_data_request_details(data_requests)
    data_requests.each { |dr| description_responses(dr).each(&:value) && supporting_documents_for(dr).to_a }
    ActiveSupport::Notifications.unsubscribe(subscriber)
    assert_operator queries, :<=, 3
  end
end
