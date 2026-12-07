class IndexChecklistsByIssue < ActiveRecord::Migration[5.2]
  def up
    add_index :checklists, :issue_id, name: 'idx_checklists_issue_lookup' unless index_exists?(:checklists, :issue_id)
  end

  def down
    if index_exists?(:checklists, :issue_id, name: 'idx_checklists_issue_lookup')
      remove_index :checklists, name: 'idx_checklists_issue_lookup'
    end
  end
end
