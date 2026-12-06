# frozen_string_literal: true

require "test_helper"

# Checks completeness of data requests.
class DataRequestTest < ActiveSupport::TestCase
  test "check completeness of started data request" do
    data_request = data_requests(:started)
    assert_equal false, data_request.attestation_complete?
    assert_equal false, data_request.pages_complete?
    assert_equal false, data_request.complete?
  end

  test "check completeness of uploads data request" do
    data_request = data_requests(:uploads)
    assert_equal false, data_request.attestation_complete?
    assert_equal false, data_request.pages_complete?
    assert_equal false, data_request.complete?
  end

  test "check completeness of data request that requests duly authorized representative signature" do
    data_request = data_requests(:duly_authorized_signature_requested)
    assert_equal false, data_request.attestation_complete?
    assert_equal false, data_request.pages_complete?
    assert_equal false, data_request.complete?
  end

  test "check completeness of completed data request" do
    data_request = data_requests(:completed)
    assert_equal true, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal true, data_request.complete?
  end

  test "check completeness of complete with duly authorized representative signature data request" do
    data_request = data_requests(:completed_with_duly_authorized_representative_signature)
    assert_equal true, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal true, data_request.complete?
  end

  test "check completeness of incomplete missing attestation data request" do
    data_request = data_requests(:incomplete_missing_attestation)
    assert_equal false, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal false, data_request.complete?
  end

  test "check completeness of incomplete missing required variable data request" do
    data_request = data_requests(:incomplete_missing_required_variable)
    assert_equal true, data_request.attestation_complete?
    assert_equal false, data_request.pages_complete?
    assert_equal false, data_request.complete?
  end

  test "check completeness of incomplete_missing_datasets data request" do
    data_request = data_requests(:incomplete_missing_datasets)
    assert_equal true, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal false, data_request.complete?
  end

  test "check completeness of submitted data request" do
    data_request = data_requests(:submitted)
    assert_equal true, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal true, data_request.complete?
  end

  test "check completeness of approved data request" do
    data_request = data_requests(:approved)
    assert_equal true, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal true, data_request.complete?
  end

  test "check completeness of resubmit data request" do
    data_request = data_requests(:resubmit)
    assert_equal true, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal true, data_request.complete?
  end

  test "check completeness of resubmitted data request" do
    data_request = data_requests(:resubmitted)
    assert_equal true, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal true, data_request.complete?
  end

  test "check completeness of expired data request" do
    data_request = data_requests(:expired)
    assert_equal true, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal true, data_request.complete?
  end

  test "check completeness of approved_that_expired data request" do
    data_request = data_requests(:approved_that_expired)
    assert_equal true, data_request.attestation_complete?
    assert_equal true, data_request.pages_complete?
    assert_equal true, data_request.complete?
  end

  test "check completeness of closed data request" do
    data_request = data_requests(:closed)
    assert_equal false, data_request.attestation_complete?
    assert_equal false, data_request.pages_complete?
    assert_equal false, data_request.complete?
  end

  test "check completeness of deleted data request" do
    data_request = data_requests(:deleted)
    assert_equal false, data_request.attestation_complete?
    assert_equal false, data_request.pages_complete?
    assert_equal false, data_request.complete?
  end

  # The per-variable query implementation that predates the batched lookups.
  def legacy_coverage(data_request, page)
    response_count = 0
    variable_count = 0
    page.variables.where(required: true).each do |variable|
      variable_count += 1
      agreement_variable = data_request.agreement_variables.find_by(final_legal_document_variable_id: variable.id)
      next if agreement_variable&.resubmission_required?
      if variable.variable_type == "checkbox" && agreement_variable&.value == "1"
        response_count += 1
      elsif variable.variable_type != "checkbox" && agreement_variable&.value.present?
        response_count += 1
      end
    end
    page.variables.where(required: false).each do |variable|
      agreement_variable = data_request.agreement_variables.find_by(final_legal_document_variable_id: variable.id)
      variable_count += 1 if agreement_variable&.resubmission_required?
    end
    [response_count, variable_count]
  end

  # Adds a required checkbox, an optional text variable, and responses that
  # require resubmission to the first page so every branch is exercised.
  def add_coverage_edge_cases
    final_legal_document = final_legal_documents(:one)
    page = final_legal_document.final_legal_document_pages.order(:position).first
    checkbox = final_legal_document.final_legal_document_variables.create!(
      name: "agree", display_name: "Agree", variable_type: "checkbox", required: true, position: 3
    )
    optional = final_legal_document.final_legal_document_variables.create!(
      name: "extra", display_name: "Extra", variable_type: "string", required: false, position: 4
    )
    page.update_columns(content: "#{page.content} \#{#{checkbox.id}} \#{#{optional.id}} \#{#{optional.id}} \#{0}")
    data_requests(:completed).agreement_variables.create!(final_legal_document_variable: checkbox, value: "1")
    data_requests(:completed).agreement_variables.create!(final_legal_document_variable: optional, value: "x", resubmission_required: true)
    data_requests(:started).agreement_variables.create!(final_legal_document_variable: checkbox, value: "0")
    data_requests(:started).agreement_variables.create!(final_legal_document_variable: optional, value: "", resubmission_required: false)
    data_requests(:completed_with_duly_authorized_representative_signature)
      .agreement_variables.find_by(final_legal_document_variable: variables_named("full_name"))
      &.update_columns(resubmission_required: true)
  end

  def variables_named(name)
    FinalLegalDocumentVariable.find_by(name: name)
  end

  test "coverage matches per variable queries for all data requests and pages" do
    add_coverage_edge_cases
    compared = 0
    outcomes = []
    DataRequest.where.not(final_legal_document_id: nil).find_each do |data_request|
      [false, true].each do |preloaded|
        request = DataRequest.find(data_request.id)
        request.preload_coverage! if preloaded
        request.final_legal_document.final_legal_document_pages.each do |page|
          expected = legacy_coverage(request, page)
          assert_equal expected, request.coverage(page), "coverage differs for data request #{request.id}, page #{page.position}, preloaded #{preloaded}"
          assert_equal expected, request.coverage(page), "second call differs (memoized) for #{request.id}"
          outcomes << expected
          compared += 1
        end
      end
    end
    assert_operator compared, :>, 10
    # The edge cases should produce different outcomes, not all the same value.
    assert_operator outcomes.uniq.size, :>=, 3, outcomes.uniq.inspect
  end

  test "preloaded coverage is cleared on reload" do
    data_request = DataRequest.find(data_requests(:completed).id).preload_coverage!
    page = data_request.final_legal_document.final_legal_document_pages.order(:position).first
    before = data_request.coverage(page)
    data_request.agreement_variables.update_all(value: "")
    assert_equal before, data_request.coverage(page), "preloaded coverage is intentionally stale"
    data_request.reload
    assert_not_equal before, data_request.coverage(page)
  end

  test "progress and page completeness are unchanged by preloading" do
    DataRequest.where.not(final_legal_document_id: nil).find_each do |data_request|
      preloaded = DataRequest.find(data_request.id).preload_coverage!
      assert_equal data_request.progress, preloaded.progress
      assert_equal data_request.pages_complete?, preloaded.pages_complete?
    end
  end
end
