# frozen_string_literal: true

require "test_helper"

# Tests that exports build a zip file of the generated spreadsheets.
class ExportTest < ActiveSupport::TestCase
  setup do
    @export = exports(:one)
    @export.update_columns(status: "started", zipped_file: nil, file_size: nil, file_created_at: nil, total_steps: 2)
  end

  def temp_file(contents, name)
    file = Tempfile.new(name)
    file.write(contents)
    file.flush
    file
  end

  test "finalize_export! zips the generated files and completes the export" do
    first = temp_file("DataRequestID,1\n", "first.csv")
    second = temp_file("DataRequestID,2\n", "second.csv")
    empty = temp_file("", "empty.csv")
    all_files = [
      ["org/first.csv", first.path],
      ["org/second.csv", second.path],
      ["org/empty.csv", empty.path],
      ["org/missing.csv", "/nonexistent/missing.csv"],
      ["org/first.csv", first.path]
    ]
    @export.finalize_export!(all_files)
    @export.reload
    assert_equal "completed", @export.status
    assert_equal 2, @export.completed_steps
    assert @export.file_created_at.present?
    assert_operator @export.file_size, :>, 0
    assert_match(/\.zip\z/, @export.zipped_file.file.filename)

    entries = {}
    Zip::File.open(@export.zipped_file.path) do |zip|
      zip.each { |entry| entries[entry.name] = entry.get_input_stream.read }
    end
    # Duplicates, empty files, and missing files are left out.
    assert_equal ["org/first.csv", "org/second.csv"], entries.keys.sort
    assert_equal "DataRequestID,1\n", entries["org/first.csv"]
    assert_equal "DataRequestID,2\n", entries["org/second.csv"]
    assert_equal 1, @export.user.notifications.where(export_id: @export.id).count
  ensure
    @export.remove_zipped_file! if @export&.zipped_file&.present?
    [first, second, empty].compact.each { |file| file.close! }
  end

  test "finalize_export! with no files creates an empty zip" do
    @export.finalize_export!([])
    @export.reload
    assert_equal "completed", @export.status
    Zip::File.open(@export.zipped_file.path) { |zip| assert_equal 0, zip.entries.size }
  ensure
    @export.remove_zipped_file! if @export&.zipped_file&.present?
  end
end
