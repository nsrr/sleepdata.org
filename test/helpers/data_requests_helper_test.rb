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
end
