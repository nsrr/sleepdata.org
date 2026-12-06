# frozen_string_literal: true

require "test_helper"

# Tests the dataset card data access logic, including the batched lookups used
# by the datasets index.
class DatasetsHelperTest < ActionView::TestCase
  attr_accessor :current_user

  # The per-dataset query implementation that predates the batched lookups.
  def legacy_data_access(dataset, user)
    requests = dataset.data_requests.where(user: user).where.not(final_legal_document_id: nil).where.not(status: "closed")
    by_status = ->(status) { requests.not_expired.find_by(status: status) }
    if by_status.call("approved") then [:approved, nil]
    elsif dataset.disable_data_requests? then [:unavailable, nil]
    elsif (r = by_status.call("submitted")) then [:submitted, r.id]
    elsif (r = by_status.call("resubmit")) then [:resubmit, r.id]
    elsif (r = by_status.call("started")) then [:started, r.id]
    elsif requests.expired.first then [:expired, nil]
    elsif dataset.final_legal_documents.count.positive? then [:request, nil]
    else [:view, nil]
    end
  end

  def classify(text, url)
    case text
    when "Data Access Approved" then [:approved, nil]
    when "Dataset Unavailable for New Requests" then [:unavailable, nil]
    when "Data Request Under Review" then [:submitted, url.id]
    when "Resubmit Data Request" then [:resubmit, url.to_s[/(\d+)/, 1].to_i]
    when "Resume Data Request" then [:started, url.to_s[/(\d+)/, 1].to_i]
    when "Data Request Expired" then [:expired, nil]
    when "Request Data Access" then [:request, nil]
    else [:view, nil]
    end
  end

  test "data_access matches per-dataset queries for every user and dataset" do
    # Edge cases: closed, expired, and deleted requests.
    open_requests = DataRequest.where(status: %w(started submitted resubmit)).where.not(final_legal_document_id: nil).order(:id).to_a
    open_requests.each_with_index do |request, index|
      case index % 4
      when 0 then request.update_columns(status: "closed", expiration_date: Time.zone.today - 1.day)
      when 1 then request.update_columns(expiration_date: Time.zone.today - 1.day)
      when 2 then request.update_columns(expiration_date: Time.zone.today)
      end
    end
    approved = DataRequest.where(status: "approved").order(:id).limit(2).to_a
    approved.first&.update_columns(expiration_date: Time.zone.today - 1.day)
    approved.second&.update_columns(deleted: true)

    datasets = Dataset.current.to_a
    users = User.current.to_a + [nil]
    compared = 0
    outcomes = Hash.new(0)
    users.each do |user|
      @current_user = user
      @data_access_requests = nil
      @data_access_final_docs = nil
      preload_data_access(datasets)
      datasets.each do |dataset|
        (text, url) = data_access(dataset)
        assert_equal legacy_data_access(dataset, user), classify(text, url),
                     "data_access differs for user #{user&.id.inspect}, dataset #{dataset.slug}"
        outcomes[classify(text, url).first] += 1
        compared += 1
      end
    end
    assert_operator compared, :>, 0
    # Guard against a vacuous comparison: fixtures should exercise several outcomes.
    assert_operator outcomes.keys.size, :>=, 4, outcomes.inspect
  end

  test "data_access without preloading falls back to a lookup for the dataset" do
    @current_user = users(:regular)
    dataset = datasets(:released)
    assert_equal legacy_data_access(dataset, @current_user), classify(*data_access(dataset).first(2))
  end

  test "preload_data_access uses a constant number of queries" do
    @current_user = users(:regular)
    datasets = Dataset.current.to_a
    assert_operator datasets.size, :>, 3
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries << payload[:sql] unless %w(SCHEMA CACHE).include?(payload[:name])
    end
    preload_data_access(datasets)
    datasets.each { |dataset| 2.times { data_access(dataset) } }
    ActiveSupport::Notifications.unsubscribe(subscriber)
    assert_equal 2, queries.size, queries.join("\n")
  end
end
