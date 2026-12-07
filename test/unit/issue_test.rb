# encoding: utf-8
#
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

require File.expand_path('../../test_helper', __FILE__)
include RedmineChecklists::TestHelper

class IssueTest < ActiveSupport::TestCase
  fixtures :projects,
           :users,
           :roles,
           :members,
           :member_roles,
           :issues,
           :issue_statuses,
           :versions,
           :trackers,
           :projects_trackers,
           :issue_categories,
           :enabled_modules,
           :enumerations,
           :attachments,
           :workflows,
           :custom_fields,
           :custom_values,
           :custom_fields_projects,
           :custom_fields_trackers,
           :time_entries,
           :journals,
           :journal_details,
           :queries

  load_plugin_fixtures :redmine_checklists,
                       :checklists

  def setup
    RedmineChecklists::TestCase.prepare
    Setting.default_language = 'en'
    @project = Project.find(1)
    @issue = Issue.create(:project => @project, :tracker_id => 1, :author_id => 1,
                          :status_id => 1, :priority => IssuePriority.first,
                          :subject => 'TestIssue')
    @checklist_1 = Checklist.create(:subject => 'TEST1', :position => 1, :issue => @issue)
    @checklist_2 = Checklist.create(:subject => 'TEST2', :position => 2, :issue => @issue, :is_done => true)
    @issue.reload
  end

  def test_issue_shouldnt_close_when_it_has_unfinished_checklists
    with_checklists_settings('block_issue_closing' => '1') do
      @issue.status_id = 5
      assert !@issue.valid?
    end
  end

  def test_validation_should_be_ignored_if_setting_disabled
    with_checklists_settings('block_issue_closing' => '0') do
      @issue.status_id = 5
      assert @issue.valid?
    end
  end

  def test_issue_should_close_when_all_checklists_finished
    with_checklists_settings('block_issue_closing' => '1') do
      @checklist_1.update(is_done: true)
      assert @issue.valid?
    end
  ensure
    @checklist_1.update(is_done: false)
  end

  def test_checklist_queries_ignore_sections_and_match_status_on_same_row
    User.current = User.find(1)
    matching = lambda do |field, op, value|
      query = IssueQuery.new(name: 'Checklist', column_names: [:checklist])
      query.filters = {}
      query.add_filter(field, op, [value])
      assert query.valid?, query.errors.full_messages.join(', ')
      query.issues(conditions: {issues: {id: [1, 2]}}).map(&:id)
    end
    assert_equal [1], matching.call('checklist_state', '=', 'partial')
    assert_equal [2], matching.call('checklist_state', '=', 'complete')
    assert_equal [1], matching.call('checklist_pending', '~', 'First')
    assert_empty matching.call('checklist_pending', '~', 'Second')
    assert_equal [2], matching.call('checklist_text', '!~', 'First')
    assert_empty matching.call('checklist_text', '~', 'New section')
  end

  def test_checklist_presence_operators
    User.current = User.find(1)
    # Issue 2 retains only its section heading. Issue 3 has no checklist.
    Checklist.where(issue_id: 2, is_section: false).delete_all
    query = IssueQuery.new(name: 'Checklist presence')
    assert_equal :list_optional, query.available_filters['checklist_state'][:type]
    matching = lambda do |operator, values|
      query.filters = {}
      query.add_filter('checklist_state', operator, values)
      assert query.valid?, query.errors.full_messages.join(', ')
      query.issues(conditions: {issues: {id: [1, 2, 3]}}).map(&:id).sort
    end
    assert_equal [1], matching.call('*', nil)
    assert_equal [2, 3], matching.call('!*', nil)
    assert_equal [2, 3], matching.call('=', ['empty'])
    assert_equal [1], matching.call('!', ['empty'])
  end
end
