class AddCachedStatsToDatasets < ActiveRecord::Migration[6.1]
  def up
    add_column :datasets, :current_files_count, :integer, null: false, default: 0
    add_column :datasets, :current_files_size, :bigint, null: false, default: 0
    add_column :datasets, :current_variables_count, :integer, null: false, default: 0

    # Backfill with one statement per column instead of one query per dataset.
    execute <<~SQL.squish
      UPDATE datasets SET
        current_files_count = COALESCE(f.files_count, 0),
        current_files_size = COALESCE(f.files_size, 0)
      FROM (
        SELECT dataset_id, COUNT(*) AS files_count, SUM(file_size) AS files_size
        FROM dataset_files
        WHERE deleted = FALSE AND is_file = TRUE
        GROUP BY dataset_id
      ) f
      WHERE f.dataset_id = datasets.id
    SQL
    execute <<~SQL.squish
      UPDATE datasets SET current_variables_count = v.variables_count
      FROM (
        SELECT variables.dataset_id, COUNT(*) AS variables_count
        FROM variables
        INNER JOIN datasets d ON d.id = variables.dataset_id
          AND variables.dataset_version_id IS NOT DISTINCT FROM d.dataset_version_id
        GROUP BY variables.dataset_id
      ) v
      WHERE v.dataset_id = datasets.id
    SQL
  end

  def down
    remove_column :datasets, :current_variables_count
    remove_column :datasets, :current_files_size
    remove_column :datasets, :current_files_count
  end
end
