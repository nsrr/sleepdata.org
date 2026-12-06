# frozen_string_literal: true

require "test_helper"

# Allows users to view and explore datasets.
class DatasetsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @dataset = datasets(:released)
  end

  test "should get editor status as editor" do
    get editor_dataset_url(datasets(:released), auth_token: users(:editor).id_and_auth_token, format: "json")
    assert_equal "{\"editor\":true,\"user_id\":#{users(:editor).id}}", response.body
    assert_response :success
  end

  test "should get non-editor status as viewer" do
    get editor_dataset_url(datasets(:released), auth_token: users(:valid).id_and_auth_token, format: "json")
    assert_equal "{\"editor\":false,\"user_id\":#{users(:valid).id}}", response.body
    assert_response :success
  end

  test "should get non-editor status as public user" do
    get editor_dataset_url(datasets(:released), auth_token: "none", format: "json")
    assert_equal '{"editor":false,"user_id":null}', response.body
    assert_response :success
  end

  test "should get folder progress as editor" do
    login(users(:editor))
    post folder_progress_dataset_url(datasets(:released), format: "js")
    assert_template "folder_progress"
    assert_response :success
  end

  test "should get public file from released dataset as viewer" do
    login(users(:valid))
    get files_dataset_url(id: datasets(:released), path: "PUBLIC_FILE.txt", format: "html")
    assert_equal File.read(assigns(:dataset).find_file("PUBLIC_FILE.txt")), response.body
  end

  test "should get public file from released dataset as public user" do
    get files_dataset_url(id: datasets(:released), path: "PUBLIC_FILE.txt", format: "html")
    assert_equal File.read(assigns(:dataset).find_file("PUBLIC_FILE.txt")), response.body
  end

  test "should get inline image for public dataset" do
    get images_dataset_url(@dataset, path: "rails.png", inline: "1")
    assert_not_nil assigns(:image_file)
    assert_template "images.html.haml"
  end

  test "should download image for public dataset" do
    get images_dataset_url(@dataset, path: "rails.png")
    assert_equal File.binread(File.join(assigns(:dataset).root_folder, "images", "rails.png")), response.body
  end

  test "should not download non-existent image for public dataset" do
    get images_dataset_url(id: @dataset, path: "where-is-rails.png")
    assert_nil assigns(:image_file)
    assert_response :success
  end

  test "should get folder from public dataset as anonymous user" do
    get files_dataset_url(@dataset, path: "subfolder")
    assert_template "files"
    assert_response :success
  end

  test "should not get redirect up a level for deleted subfolder from public dataset as anonymous user" do
    get files_dataset_url(@dataset, path: "deleted_subfolder")
    assert_redirected_to files_dataset_url(@dataset, path: "")
  end

  test "should get folder from public dataset as regular user" do
    login(users(:valid))
    get files_dataset_url(@dataset, path: "subfolder")
    assert_template "files"
    assert_response :success
  end

  test "should get files from public dataset as anonymous user" do
    get files_dataset_url(@dataset, path: "DOWNLOAD_ME.txt", format: "html")
    assert_equal File.read(assigns(:dataset).find_file("DOWNLOAD_ME.txt")), response.body
  end

  test "should get files from public dataset as regular user" do
    login(users(:valid))
    get files_dataset_url(@dataset, path: "DOWNLOAD_ME.txt", format: "html")
    assert_equal File.read(assigns(:dataset).find_file("DOWNLOAD_ME.txt")), response.body
  end

  test "should get file preview for image file in public dataset" do
    get files_dataset_url(@dataset, path: "previews/rails.png", preview: "1")
    assert_not_nil assigns(:dataset_file)
    assert_template "dataset_files/show"
    assert_response :success
  end

  test "should get file preview for markdown file in public dataset" do
    get files_dataset_url(@dataset, path: "previews/markup.md", preview: "1")
    assert_not_nil assigns(:dataset_file)
    assert_template "dataset_files/show"
    assert_response :success
  end

  test "should get file preview for pdf file in public dataset" do
    get files_dataset_url(@dataset, path: "previews/blank.pdf", preview: "1")
    assert_not_nil assigns(:dataset_file)
    assert_template "dataset_files/show"
    assert_response :success
  end

  test "should get inline file preview for pdf file in public dataset" do
    get files_dataset_url(@dataset, path: "previews/blank.pdf", inline: "1")
    assert_not_nil assigns(:dataset_file)
    assert_template nil
    assert_response :success
  end

  test "should display no files if root files folder does not exists" do
    get files_dataset_url(datasets(:released_with_no_files_folder))
    assert_template "files"
    assert_response :success
  end

  test "should get files from subfolder from public dataset as anonymous user" do
    get files_dataset_url(@dataset, path: "subfolder/1.txt", format: "html")
    assert_equal File.read(assigns(:dataset).find_file("subfolder/1.txt")), response.body
  end

  test "should get files from subfolder from public dataset as regular user" do
    login(users(:valid))
    get files_dataset_url(@dataset, path: "subfolder/1.txt", format: "html")
    assert_equal File.read(assigns(:dataset).find_file("subfolder/1.txt")), response.body
  end

  test "should not get files from unreleased dataset as anonymous user" do
    get files_dataset_url(datasets(:unreleased), path: "HIDDEN_FILE.txt", format: "html")
    assert_redirected_to datasets_url
  end

  test "should not get files from unreleased dataset as regular user" do
    login(users(:valid))
    get files_dataset_url(datasets(:unreleased), path: "HIDDEN_FILE.txt", format: "html")
    assert_redirected_to datasets_url
  end

  test "should get files from unreleased dataset as approved user using auth token" do
    get files_dataset_url(
      datasets(:unreleased),
      path: "HIDDEN_FILE.txt",
      auth_token: users(:insider1).id_and_auth_token,
      format: "html"
    )
    assert_equal File.read(assigns(:dataset).find_file("HIDDEN_FILE.txt")), response.body
  end

  test "should get logo from public dataset as anonymous user" do
    get logo_dataset_url(@dataset)
    assert_equal File.binread(assigns(:dataset).logo.path), response.body
  end

  test "should get logo from public dataset as regular user" do
    login(users(:valid))
    get logo_dataset_url(@dataset)
    assert_equal File.binread(assigns(:dataset).logo.path), response.body
  end

  test "should not get logo from unreleased dataset as anonymous user" do
    get logo_dataset_url(datasets(:unreleased))
    assert_redirected_to datasets_url
  end

  test "should not get logo from unreleased dataset as regular user" do
    login(users(:valid))
    get logo_dataset_url(datasets(:unreleased))
    assert_redirected_to datasets_url
  end

  test "should not get non-existent file from public dataset as anonymous user" do
    get files_dataset_url(@dataset, path: "subfolder/subsubfolder/3.txt", format: "html")
    assert_redirected_to files_dataset_url(assigns(:dataset), path: "subfolder")
  end

  test "should confirm access to public file" do
    get access_dataset_url(@dataset, path: "PUBLIC_FILE.txt")
    assert_equal "{\"dataset_id\":#{@dataset.id},\"result\":true,\"path\":\"PUBLIC_FILE.txt\"}", response.body
    assert_response :success
  end

  test "should confirm access to released dataset file with approved data request" do
    login(data_requests(:approved).user)
    get access_dataset_url(@dataset, path: "ACCESS_REQUIRED.txt")
    assert_equal "{\"dataset_id\":#{@dataset.id},\"result\":true,\"path\":\"ACCESS_REQUIRED.txt\"}", response.body
    assert_response :success
  end

  test "should deny access to released dataset file with expired data request" do
    login(data_requests(:expired).user)
    get access_dataset_url(@dataset, path: "ACCESS_REQUIRED.txt")
    assert_equal "{\"dataset_id\":#{@dataset.id},\"result\":false,\"path\":\"ACCESS_REQUIRED.txt\"}", response.body
    assert_response :success
  end

  test "should deny access to released dataset file without approved data request" do
    login(data_requests(:started).user)
    get access_dataset_url(@dataset, path: "ACCESS_REQUIRED.txt")
    assert_equal "{\"dataset_id\":#{@dataset.id},\"result\":false,\"path\":\"ACCESS_REQUIRED.txt\"}", response.body
    assert_response :success
  end

  test "should deny access to non-existent file" do
    get access_dataset_url(@dataset, path: "DOES_NOT_EXIST.txt")
    assert_equal "{\"dataset_id\":#{@dataset.id},\"result\":false,\"path\":null}", response.body
    assert_response :success
  end

  test "should get index" do
    get datasets_url
    assert_response :success
  end

  test "should get index for logged in user" do
    login(users(:valid))
    get datasets_url
    assert_response :success
    assert_not_nil assigns(:datasets)
  end

  test "should show public dataset to anonymous user" do
    get dataset_url(@dataset)
    assert_response :success
  end

  test "should show public dataset to logged in user" do
    login(users(:valid))
    get dataset_url(@dataset)
    assert_response :success
  end

  test "should not show unreleased dataset to anonymous user" do
    get dataset_url(datasets(:unreleased))
    assert_redirected_to datasets_url
  end

  test "should show unreleased dataset to editor of unreleased dataset" do
    login(users(:editor_on_unreleased))
    get dataset_url(datasets(:unreleased))
    assert_response :success
  end

  test "should not show unreleased dataset to logged in user" do
    login(users(:valid))
    get dataset_url(datasets(:unreleased))
    assert_redirected_to datasets_url
  end

  test "should show public page to anonymous user" do
    assert_difference("DatasetPageAudit.count") do
      get pages_dataset_url(id: @dataset, path: "VIEW_ME.md", format: "html")
    end
    assert_response :success
  end

  test "should show public page to logged in user" do
    login(users(:valid))
    assert_difference("DatasetPageAudit.count") do
      get pages_dataset_url(id: @dataset, path: "VIEW_ME.md", format: "html")
    end
    assert_response :success
  end

  test "should show public page in subfolder to anonymous user" do
    assert_difference("DatasetPageAudit.count") do
      get pages_dataset_url(id: @dataset, path: "subfolder/MORE_INFO.txt", format: "html")
    end
    assert_response :success
  end

  test "should show public page in subfolder to logged in user" do
    login(users(:valid))
    assert_difference("DatasetPageAudit.count") do
      get pages_dataset_url(id: @dataset, path: "subfolder/MORE_INFO.txt", format: "html")
    end
    assert_response :success
  end

  test "should show directory of pages in subfolder" do
    get pages_dataset_url(id: @dataset, path: "subfolder", format: "html")
    assert_template "pages"
    assert_response :success
  end

  test "should not get non-existent page from public dataset as anonymous user" do
    get pages_dataset_url(id: @dataset, path: "subfolder/subsubfolder/3.md", format: "html")
    assert_redirected_to pages_dataset_url(assigns(:dataset), path: "subfolder")
  end

  test "should show cached file and variable counts on index" do
    dataset = datasets(:released)
    dataset.update_columns(current_files_count: 1234, current_files_size: 5.megabytes, current_variables_count: 42)
    get datasets_url
    assert_response :success
    assert_select "#dataset-card-#{dataset.id}", text: /1,234 Files/
    assert_select "#dataset-card-#{dataset.id}", text: /5 MB/
    assert_select "#dataset-card-#{dataset.id}", text: /42 Variables/
  end

  test "should hide file and variable counts on index when cached counts are zero" do
    dataset = datasets(:released)
    dataset.update_columns(current_files_count: 0, current_files_size: 0, current_variables_count: 0)
    get datasets_url
    assert_response :success
    assert_select "#dataset-card-#{dataset.id}", text: /Files/, count: 0
    assert_select "#dataset-card-#{dataset.id}", text: /Variables/, count: 0
  end

  test "datasets index query count does not grow with the number of datasets" do
    count_queries = lambda do
      queries = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries += 1 unless %w(SCHEMA CACHE).include?(payload[:name])
      end
      get datasets_url
      assert_response :success
      ActiveSupport::Notifications.unsubscribe(subscriber)
      queries
    end
    baseline = count_queries.call
    5.times do |i|
      Dataset.create!(
        user: users(:admin), organization: organizations(:one), name: "Extra #{i}", slug: "extra-#{i}",
        released: true, release_date: Time.zone.today, description: "Extra dataset #{i}",
        current_files_count: 3, current_files_size: 1024, current_variables_count: 3
      )
    end
    assert_equal baseline, count_queries.call
  end
end
