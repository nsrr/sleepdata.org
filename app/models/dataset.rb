# frozen_string_literal: true

# Encompasses the documentation, files, and variables of a set of data from a
# single study.
class Dataset < ApplicationRecord
  ORDERS = {
    "alphabetical" => "datasets.name",
    "name desc" => "datasets.name desc",
    "name" => "datasets.name",
    "newest" => "datasets.release_date desc, datasets.name desc",
    "oldest" => "datasets.release_date, datasets.name",
    "popular" => "datasets.popularity desc",
    "unpopular" => "datasets.popularity"
  }
  DEFAULT_ORDER = "datasets.featured desc, datasets.name"

  FILES_PER_PAGE = 100

  mount_uploader :logo, ImageUploader

  # Callbacks
  after_create_commit :create_folders
  after_touch :recalculate_rating!
  after_touch :recalculate_popularity!

  # Concerns
  include Deletable
  include Documentable
  include Gitable
  include Forkable
  include Searchable

  def self.searchable_attributes
    %w(name slug)
  end

  # Scopes
  scope :released, -> { current.where(released: true) }
  scope :with_editor, ->(arg) do
    left_outer_joins(:dataset_users, organization: :organization_users).where(user: arg).or(
      left_outer_joins(:dataset_users, organization: :organization_users).merge(
        DatasetUser.where(role: "editor", user: arg)
      )
    ).or(
      left_outer_joins(:dataset_users, organization: :organization_users).merge(
        OrganizationUser.where(editor: true, user: arg)
      )
    ).current.distinct
  end

  scope :with_review_editors, ->(arg) do
    left_outer_joins(:dataset_users, organization: :organization_users).where(user: arg).or(
      left_outer_joins(:dataset_users, organization: :organization_users).merge(
        DatasetUser.where(role: "reviewer", user: arg)
      )
    ).or(
      left_outer_joins(:dataset_users, organization: :organization_users).merge(
        OrganizationUser.where(review_role: %w(principal regular), user: arg)
      )
    ).current.distinct
  end

  scope :with_review_viewers, ->(arg) do
    left_outer_joins(:dataset_users, organization: :organization_users).where(user: arg).or(
      left_outer_joins(:dataset_users, organization: :organization_users).merge(
        DatasetUser.where(role: "reviewer", user: arg)
      )
    ).or(
      left_outer_joins(:dataset_users, organization: :organization_users).merge(
        OrganizationUser.where(review_role: %w(principal regular viewer), user: arg)
      )
    ).current.distinct
  end

  # Each access path is an id subquery instead of one wide LEFT JOIN across data requests,
  # dataset users and organization users. The join fanned out to (requests x org members)
  # rows per dataset and needed DISTINCT plus a large sort; with subqueries each dataset
  # appears once, so no DISTINCT is needed.
  scope :with_viewer_or_editor_or_approved, ->(arg) do
    approved = DataRequest.current.not_expired.where(status: "approved", user_id: arg)
    base = current
    base.where(released: true)
      .or(base.where(user_id: arg))
      .or(base.where(id: DatasetUser.where(user_id: arg).select(:dataset_id)))
      .or(base.where(organization_id: OrganizationUser.where(user_id: arg).select(:organization_id)))
      .or(base.where(id: Request.where(agreement_id: approved.select(:id)).select(:dataset_id)))
  end

  # Validations
  validates :name, :slug, presence: true
  validates :slug, uniqueness: { scope: :deleted, case_sensitive: false }
  validates :slug, format: { with: /\A(?!\Anew\Z)[a-z][a-z0-9\-]*\Z/ }
  validates :subjects, numericality: { greater_than_or_equal_to: 0 }
  validates :age_min, numericality: { greater_than_or_equal_to: 0 }
  validates :age_min, numericality: { less_than_or_equal_to: :age_max, message: "must be less than or equal to Age Maximum" }, if: :age_max
  validates :age_max, numericality: { greater_than_or_equal_to: :age_min, message: "must be greater than or equal to Age Minimum" }, if: :age_min
  validates :age_max, numericality: { greater_than_or_equal_to: 0 }, unless: :age_min
  validates :git_repository, format: { with: /https\:\/\/[[a-z][A-Z]\d\/\-\_\:\.]+/ }, allow_blank: true

  # Relationships
  belongs_to :user
  belongs_to :dataset_version, optional: true
  belongs_to :organization
  has_many :dataset_versions
  has_many :dataset_file_audits
  has_many :dataset_page_audits
  has_many :dataset_users
  has_many :domains
  has_many :forms
  has_many :variables
  has_many :variable_forms
  has_many :requests
  has_many :agreements, -> { current }, through: :requests
  has_many :data_requests, -> { current }, through: :requests, source: :agreement, class_name: "DataRequest"
  has_many :dataset_files
  has_many :dataset_reviews, -> { order(rating: :desc, id: :desc) }
  has_many :legal_document_datasets
  has_many :legal_documents, through: :legal_document_datasets
  has_many :final_legal_documents, -> { order(published_at: :desc) }, through: :legal_documents
  has_many :dataset_pages

  def breadcrumb_slug
    slug.tr("-", " ")
  end

  def recalculate_rating!
    ratings = dataset_reviews.where.not(rating: nil).pluck(:rating)
    update rating: ratings.present? ? ratings.inject(&:+).to_f / ratings.count : 3
  end

  def recalculate_popularity!
    update popularity: data_requests.distinct.count(:user_id)
  end

  def chartable_variables
    variables.order("commonly_used desc", :folder, :name)
  end

  def current_variables
    variables.where(dataset_version_id: dataset_version)
  end

  # Refreshes the file and variable statistics cached on the dataset (shown on
  # the datasets index) so pages do not need to aggregate `dataset_files` and
  # `variables` for every dataset on every load. Called after files are synced
  # and when the default dictionary version changes.
  def recompute_cached_stats!
    files_count, files_size = dataset_files.current.where(is_file: true).pick(
      Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(file_size), 0)")
    )
    update_columns(
      current_files_count: files_count.to_i,
      current_files_size: files_size.to_i,
      current_variables_count: current_variables.count
    )
  end

  def editor?(current_user)
    return false unless current_user

    editors.where(id: current_user).count == 1
  end

  def editors
    User.current.where(id: user_id).or(
      User.current.where(id: dataset_users.where(role: "editor").select(:user_id))
    ).or(
      User.current.where(id: organization.organization_users.where(editor: true).select(:user_id))
    )
  end

  def reviewers
    User.current.where(id: dataset_users.where(role: "reviewer").select(:user_id)).or(
      User.current.where(id: organization.organization_users.where(review_role: %w(regular principal)).select(:user_id))
    )
  end

  def viewers
    User.current.where(id: user_id).or(
      User.current.where(id: dataset_users.where(role: "viewer").select(:user_id))
    ).or(
      User.current.where(id: organization.organization_users.select(:user_id))
    )
  end

  # Reviewers, editors, and viewers for many datasets in four queries (instead of
  # three queries per dataset), returned as
  # `{ dataset_id => { reviewers: [User], editors: [User], viewers: [User] } }`
  # with each list ordered by full name. Uses the same definitions as
  # #reviewers, #editors, and #viewers.
  def self.role_users_by_dataset(datasets)
    datasets = datasets.to_a
    dataset_ids = datasets.map(&:id)
    organization_ids = datasets.map(&:organization_id).uniq
    dataset_roles = Hash.new { |hash, key| hash[key] = Hash.new { |inner, role| inner[role] = [] } }
    DatasetUser.where(dataset_id: dataset_ids, role: %w(reviewer editor viewer))
               .pluck(:dataset_id, :role, :user_id).each do |dataset_id, role, user_id|
      dataset_roles[dataset_id][role] << user_id
    end
    organization_users = OrganizationUser.where(organization_id: organization_ids)
                                         .pluck(:organization_id, :user_id, :editor, :review_role)
                                         .group_by(&:first)

    ids_by_dataset = datasets.to_h do |dataset|
      members = organization_users[dataset.organization_id] || []
      [
        dataset.id,
        {
          reviewers: dataset_roles[dataset.id]["reviewer"] +
                     members.select { |_, _, _, review_role| %w(regular principal).include?(review_role) }.map { |_, user_id, _, _| user_id },
          editors: [dataset.user_id] + dataset_roles[dataset.id]["editor"] +
                   members.select { |_, _, editor, _| editor }.map { |_, user_id, _, _| user_id },
          viewers: [dataset.user_id] + dataset_roles[dataset.id]["viewer"] + members.map { |_, user_id, _, _| user_id }
        }
      ]
    end

    all_ids = ids_by_dataset.values.flat_map(&:values).flatten.compact.uniq
    users = User.current.where(id: all_ids).order(:full_name).to_a
    ids_by_dataset.transform_values do |roles|
      roles.transform_values { |ids| users.select { |user| ids.include?(user.id) } }
    end
  end

  def approved_data_request?(current_user)
    agreements.where(status: "approved", user: current_user).not_expired.count.positive?
  end

  def to_param
    slug_was
  end

  def self.find_by_param(input)
    find_by(slug: input)
  end

  def folder_name
    Rails.env.test? ? slug : id.to_s
  end

  def root_folder
    File.join(CarrierWave::Uploader::Base.root, "datasets", folder_name)
  end

  def files_folder
    File.join(root_folder, "files")
  end

  def reset_index_in_background!(path, recompute: false)
    fork_process(:reset_index!, path, recompute: recompute)
  end

  def reset_index!(params_path, recompute: false)
    full_path = find_file(params_path)
    return unless full_path && File.directory?(full_path)
    path = full_path.gsub(%r{^#{files_folder}/}, "")
    # FileUtils.mkpath(full_path) # TODO: Potentially add this.
    generate_new_files_in_folder_with_lock(path, recompute: recompute)
  end

  def generate_new_files_in_folder_with_lock(path, recompute: false)
    lock_folder!(path)
    prune_existing_dataset_files(path, recompute: recompute)
    generate_new_files_in_folder(path)
    recompute_cached_stats!
  ensure
    lock_file = File.join(files_folder, path.to_s, ".sleepdata.md5inprogress")
    File.delete(lock_file) if File.exist?(lock_file) && File.file?(lock_file)
  end

  def lock_folder!(location = nil)
    lock_file = File.join(files_folder, location.to_s, ".sleepdata.md5inprogress")
    File.write(lock_file, "")
  end

  def prune_existing_dataset_files(path, recompute: false)
    folder = path.blank? ? "" : "#{path}/"
    dataset_files.where(folder: folder).update_all file_checksum_md5: nil if recompute
    dataset_files.where(folder: folder).find_each(&:verify_file!)
  end

  def non_root_dataset_files
    dataset_files.current.where.not(file_name: "")
  end

  def all_files(path)
    Dir.glob(File.join(files_folder, path.to_s)) + Dir.glob(File.join(files_folder, path.to_s, "*"))
  end

  def generate_new_files_in_folder(path)
    all_files(path).each do |file|
      find_or_create_dataset_file(file)
    end
  end

  def find_or_create_dataset_file(file)
    full_path = file.gsub(%r{^#{files_folder}/}, "")
    file_name = File.basename(full_path)
    folder = full_path.gsub(/#{Regexp.escape(file_name)}$/, "")
    file_size = File.size(file)
    file_time = File.mtime(file)
    is_file = File.file?(file)
    dataset_file = dataset_files.where(full_path: full_path)
                                .first_or_create(
                                  folder: folder, file_name: file_name,
                                  file_size: file_size, file_time: file_time,
                                  is_file: is_file
                                )
    dataset_file.update(
      folder: folder, file_name: file_name, file_size: file_size,
      file_time: file_time, is_file: is_file, deleted: false
    )
    dataset_file.generate_checksum_md5!
    # These are set elsewhere and shouldn't be overwritten
    # :publicly_available, :archived
  end

  def current_folder_locked?(location)
    lock_file = File.join(files_folder, location.to_s, ".sleepdata.md5inprogress")
    File.exist?(lock_file)
  end

  def file_path(file)
    file.gsub(files_folder + "/", "")
  end

  def find_file_folder(path)
    folders = path.to_s.split("/").collect(&:strip)
    clean_folder_path = nil
    # Navigate to relative folder
    folders.each do |folder|
      dataset_file = dataset_files.current.find_by(full_path: [clean_folder_path, folder].compact.join("/"), is_file: false)
      if dataset_file
        clean_folder_path = [clean_folder_path, dataset_file.file_name].compact.join("/")
      else
        break
      end
    end
    clean_folder_path.to_s
  end

  def find_file(path)
    folders = path.to_s.split("/")[0..-2].collect(&:strip)
    name = path.to_s.split("/").last.to_s.strip
    clean_folder_path = find_file_folder(folders.join("/"))
    entries = Dir.entries(File.join(files_folder, clean_folder_path)).reject { |e| e.first == "." }
    clean_file_name = entries.find { |e| e == name }
    File.join(files_folder, clean_folder_path, clean_file_name.to_s)
  end

  def recompute_datasets_folder_indices_in_background(folders)
    fork_process(:recompute_datasets_folder_indices, folders)
  end

  def recompute_datasets_folder_indices(folders)
    reset_index!(nil, recompute: true)
    folders.each do |folder|
      if File.exist?(File.join(files_folder, folder))
        reset_index!(folder, recompute: true)
      end
    end
  end

  def create_page_audit!(current_user, page_path, remote_ip)
    dataset_page_audits.create(user_id: (current_user ? current_user.id : nil),
                               page_path: page_path,
                               remote_ip: remote_ip)
  end

  def info_present?
    info_what.present? || info_who.present? || info_when.present? || info_funded_by.present?
  end

  def create_folders
    FileUtils.mkdir_p files_folder
  end

  def final_legal_document_for_user(current_user)
    final_legal_documents.find_by(data_user_type: ["both", current_user&.data_user_type], commercial_type: ["both", current_user&.commercial_type])
  end

  def specify_data_user_type?(current_user)
    current_user&.data_user_type.blank? && final_legal_documents.count.positive? && final_legal_documents.where(data_user_type: "both").count.zero?
  end

  def specify_commercial_type?(current_user)
    current_user&.commercial_type.blank? && final_legal_documents.count.positive? && final_legal_documents.where(commercial_type: "both").count.zero?
  end
end
