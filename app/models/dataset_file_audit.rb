# frozen_string_literal: true

# Tracks the number of files downloaded per dataset and by user.
class DatasetFileAudit < ApplicationRecord
  # Callbacks
  # Keep the download totals cached on the dataset current so the admin stats
  # page does not have to scan this (very large) table.
  after_create_commit :add_to_dataset_download_totals
  after_destroy_commit :remove_from_dataset_download_totals

  # Relationships
  belongs_to :dataset
  belongs_to :user, optional: true

  # Scopes
  scope :all_members, -> { where.not(user_id: nil) }
  scope :regular_members, -> { joins(:user).merge(User.regular_members) }
  scope :aug_members, -> { joins(:user).merge(User.aug_members) }
  scope :core_members, -> { joins(:user).merge(User.core_members) }
  scope :aug_or_core_members, -> { joins(:user).merge(User.aug_or_core_members) }
  scope :public_downloads, -> { where(user_id: nil) }

  # Methods

  def self.year(year)
    where "extract(year from dataset_file_audits.created_at) = ?", year
  end

  # Recomputes the cached download totals for every dataset in one grouped scan.
  def self.reset_dataset_download_totals!
    totals = group(:dataset_id).pluck(:dataset_id, Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(file_size), 0)"))
    Dataset.update_all(download_files_count: 0, download_files_size: 0)
    totals.each do |dataset_id, count, size|
      Dataset.where(id: dataset_id).update_all(download_files_count: count, download_files_size: size)
    end
  end

  private

  def add_to_dataset_download_totals
    Dataset.update_counters(dataset_id, download_files_count: 1, download_files_size: file_size.to_i)
  end

  def remove_from_dataset_download_totals
    Dataset.update_counters(dataset_id, download_files_count: -1, download_files_size: -file_size.to_i)
  end
end
