# This file is a part of Redmine Checklists (redmine_checklists) plugin,
# issue checklists management plugin for Redmine
#
# Copyright (C) 2011-2026 RedmineUP
# http://www.redmineup.com/
#
# redmine_checklists is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# redmine_checklists is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with redmine_checklists.  If not, see <http://www.gnu.org/licenses/>.

require_dependency "issue_query"
module RedmineChecklists
  module Patches
    class ChecklistColumn < QueryColumn
      def value_object(issue)
        return unless User.current.allowed_to?(:view_checklists, issue.project)
        issue.checklists.map(&:history_label).join("\n")
      end
      alias value value_object
    end

    module Columns
      def column_content(column, item)
        return super unless column.is_a?(ChecklistColumn)
        lines = column.value(item).to_s.lines.map do |line|
          line.chomp.sub(/\A☑ /, '☑️ ').sub(/\A☐ /, '⬜ ')
        end
        content_tag(:div, safe_join(lines, tag.br), style: 'text-align:left;white-space:normal')
      end
    end

    module IssueQueryPatch
      def available_columns
        cols = super
        if User.current.allowed_to?(:view_checklists, project, global: true) && !cols.any? { |c| c.name == :checklist }
          cols << ChecklistColumn.new(:checklist)
        end
        cols
      end

      def issues(options = {})
        super.tap do |rows|
          next unless has_column?(:checklist)
          loader = ActiveRecord::Associations::Preloader
          if ActiveRecord::VERSION::MAJOR >= 7
            loader.new(records: rows, associations: :checklists).call
          else
            loader.new.preload(rows, :checklists)
          end
        end
      end

      STATES = {'empty' => :cl_empty, 'open' => :cl_open, 'partial' => :cl_partial, 'complete' => :cl_complete}.freeze
      TEXT_FIELDS = {'checklist_text' => nil, 'checklist_done' => :done,
                     'checklist_pending' => :pending}.freeze

      def initialize_available_filters
        super
        return unless User.current.allowed_to?(:view_checklists, project, global: true)
        add_available_filter('checklist_state', type: :list_optional,
          values: STATES.map { |key, label| [l(label), key] })
        TEXT_FIELDS.each_key { |key| add_available_filter(key, type: :text) }
      end

      TEXT_FIELDS.each_key do |key|
        define_method("sql_for_#{key}_field") do |field, operator, values|
          clauses = [checklist_status_sql(TEXT_FIELDS.fetch(field))].compact
          unless %w[* !*].include?(operator)
            clauses << sql_for_field(field, operator == '!~' ? '~' : operator, values, 'c', 'subject')
          end
          match = checklist_exists(clauses)
          checklist_scope(%w[!* !~].include?(operator) ? "NOT (#{match})" : match)
        end
      end

      def sql_for_checklist_state_field(_field, operator, values)
        return checklist_scope(checklist_exists([])) if operator == '*'
        return checklist_scope("NOT #{checklist_exists([])}") if operator == '!*'

        done = checklist_exists([checklist_status_sql(:done)])
        pending = checklist_exists([checklist_status_sql(:pending)])
        conditions = {'empty' => "NOT #{checklist_exists([])}", 'open' => "#{pending} AND NOT #{done}",
                      'partial' => "#{pending} AND #{done}", 'complete' => "#{done} AND NOT #{pending}"}
        matches = conditions.values_at(*values).compact.join(' OR ')
        return '1=0' if matches.empty?
        checklist_scope(operator == '!' ? "NOT (#{matches})" : matches)
      end

      private

      def checklist_status_sql(status)
        case status
        when :done then "c.is_done = #{Checklist.connection.quoted_true}"
        when :pending then "(c.is_done IS NULL OR c.is_done = #{Checklist.connection.quoted_false})"
        end
      end

      def checklist_exists(conditions)
        where = (["c.issue_id = #{Issue.table_name}.id", "(c.is_section IS NULL OR c.is_section = #{Checklist.connection.quoted_false})"] + conditions).join(' AND ')
        "EXISTS (SELECT 1 FROM #{Checklist.table_name} c WHERE #{where})"
      end

      def checklist_scope(condition)
        allowed = Project.allowed_to_condition(User.current, :view_checklists)
        "(#{Issue.table_name}.project_id IN (SELECT id FROM #{Project.table_name} WHERE #{allowed}) AND (#{condition}))"
      end
    end
  end
end

IssueQuery.prepend(RedmineChecklists::Patches::IssueQueryPatch)
QueriesHelper.prepend(RedmineChecklists::Patches::Columns)
