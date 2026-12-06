# frozen_string_literal: true

require "test_helper"

# Test to check that dataset files can be uploaded.
class Api::V1::DictionaryControllerTest < ActionDispatch::IntegrationTest
  test "should get success if file is uploaded" do
    post api_v1_dictionary_upload_file_url, params: {
      dataset: datasets(:released).to_param,
      auth_token: users(:editor).id_and_auth_token,
      file: fixture_file_upload("../../support/images/rails.png"),
      folder: "datasets"
    }
    assert_equal "{\"upload\":\"success\"}", response.body
    assert_response :success
  end

  test "should get failed if file does not exist after upload" do
    post api_v1_dictionary_upload_file_url, params: {
      dataset: datasets(:released).to_param,
      auth_token: users(:editor).id_and_auth_token,
      file: ""
    }
    assert_equal "{\"upload\":\"failed\"}", response.body
    assert_response :success
  end

  test "should refresh cached stats when updating the default version" do
    dataset = datasets(:released)
    dataset.update_columns(current_variables_count: 0)
    version = dataset_versions(:released_two)
    post api_v1_dictionary_update_default_version_url, params: {
      dataset: dataset.to_param,
      auth_token: users(:editor).id_and_auth_token,
      version: version.version
    }
    assert_equal "{\"version_update\":\"success\"}", response.body
    dataset.reload
    assert_equal version.id, dataset.dataset_version_id
    assert_equal dataset.variables.where(dataset_version_id: version.id).count, dataset.current_variables_count
  end
end
