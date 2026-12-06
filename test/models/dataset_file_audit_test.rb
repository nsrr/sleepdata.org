# frozen_string_literal: true

require "test_helper"

# Tests that download totals cached on datasets stay in sync with the audit log.
class DatasetFileAuditTest < ActiveSupport::TestCase
  setup do
    @dataset = datasets(:released)
    @dataset.update_columns(download_files_count: 0, download_files_size: 0)
  end

  def create_audit(file_size)
    @dataset.dataset_file_audits.create!(user: users(:regular), file_path: "file.csv", file_size: file_size)
  end

  test "creating an audit adds to the dataset download totals" do
    create_audit(100)
    create_audit(250)
    assert_equal [2, 350], @dataset.reload.slice(:download_files_count, :download_files_size).values
  end

  test "a missing file size counts as a download of size zero" do
    create_audit(nil)
    assert_equal [1, 0], @dataset.reload.slice(:download_files_count, :download_files_size).values
  end

  test "destroying an audit removes it from the dataset download totals" do
    create_audit(100)
    audit = create_audit(250)
    audit.destroy
    assert_equal [1, 100], @dataset.reload.slice(:download_files_count, :download_files_size).values
  end

  test "reset_dataset_download_totals! recomputes totals from the audit log" do
    create_audit(100)
    create_audit(250)
    @dataset.update_columns(download_files_count: 99, download_files_size: 99)
    datasets(:unreleased).update_columns(download_files_count: 7, download_files_size: 7)
    DatasetFileAudit.reset_dataset_download_totals!
    assert_equal [2, 350], @dataset.reload.slice(:download_files_count, :download_files_size).values
    assert_equal [0, 0], datasets(:unreleased).reload.slice(:download_files_count, :download_files_size).values
  end
end
