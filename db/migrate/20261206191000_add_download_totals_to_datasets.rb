class AddDownloadTotalsToDatasets < ActiveRecord::Migration[6.1]
  def up
    add_column :datasets, :download_files_count, :bigint, null: false, default: 0
    add_column :datasets, :download_files_size, :bigint, null: false, default: 0

    # Backfill from the audit log in a single grouped scan.
    execute <<~SQL.squish
      UPDATE datasets SET
        download_files_count = a.files_count,
        download_files_size = a.files_size
      FROM (
        SELECT dataset_id, COUNT(*) AS files_count, COALESCE(SUM(file_size), 0) AS files_size
        FROM dataset_file_audits
        GROUP BY dataset_id
      ) a
      WHERE a.dataset_id = datasets.id
    SQL
  end

  def down
    remove_column :datasets, :download_files_size
    remove_column :datasets, :download_files_count
  end
end
