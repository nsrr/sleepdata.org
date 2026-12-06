# frozen_string_literal: true

require "test_helper"

class FinalLegalDocumentPageTest < ActiveSupport::TestCase
  # test "the truth" do
  #   assert true
  # end

  # The per-variable implementation that predates the single query lookup.
  def legacy_variable_ids(page)
    ids = []
    page.content.to_s.gsub(/\#{(\d+)}/) do
      v = page.final_legal_document.final_legal_document_variables.find_by(id: $1)
      ids << v.id if v
    end
    ids
  end

  test "variables finds referenced current variables with one query for the lookup" do
    page = final_legal_document_pages(:two)
    full_name = final_legal_document_variables(:full_name)
    deleted = final_legal_document_variables(:specific_purpose)
    deleted.update_columns(deleted: true)
    page.update_columns(content: "A \#{#{full_name.id}} B \#{#{full_name.id}} C \#{#{deleted.id}} D \#{999999999} E \#{99999999999999999999}")
    assert_equal legacy_variable_ids(page).uniq.sort, page.variables.pluck(:id).sort
    assert_equal [full_name.id], page.variables.pluck(:id)
    queries = 0
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    page.variables.to_a
    ActiveSupport::Notifications.unsubscribe(subscriber)
    assert_equal 1, queries
  end

  test "variables is empty for content without variables" do
    page = final_legal_document_pages(:one)
    page.update_columns(content: "No variables here")
    assert_empty page.variables
    assert_empty legacy_variable_ids(page)
  end

  test "variables matches the per-variable lookup for every page" do
    FinalLegalDocumentPage.find_each do |page|
      assert_equal legacy_variable_ids(page).uniq.sort, page.variables.pluck(:id).sort, "differs for page #{page.id}"
    end
  end
end
