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

class ChecklistsController < ApplicationController

  before_action :find_checklist_item, :except => [:index, :create, :custom_field_done]
  before_action :find_issue_by_id, :only => [:index, :create, :custom_field_done]
  before_action :authorize, :except => [:done, :custom_field_done]
  helper :issues
  accept_api_auth :index, :update, :destroy, :create, :show

  def index
    @checklists = @issue.checklists
    respond_to do |format|
      format.api
    end
  end

  def show
    respond_to do |format|
      format.api
    end
  end

  def destroy
    with_issue_journal { @checklist_item.destroy! }
    respond_to do |format|
      format.api { render_api_ok }
    end
  end

  def create
    @checklist_item = Checklist.new
    @checklist_item.safe_attributes = params[:checklist]
    @checklist_item.issue = @issue
    respond_to do |format|
      format.api {
        if with_issue_journal { @checklist_item.save }
          recalculate_issue_ratio(@checklist_item)
          render :action => 'show', :status => :created, :location => checklist_url(@checklist_item)
        else
          render_validation_errors(@checklist_item)
        end
      }
    end
  end

  def update
    respond_to do |format|
      format.api {
        saved = with_issue_journal do
          @checklist_item.safe_attributes = params[:checklist]
          if @checklist_item.issue_id_changed?
            target = Issue.visible.find(@checklist_item.issue_id)
            raise ::Unauthorized unless User.current.allowed_to?(:edit_checklists, target.project)
          end
          @checklist_item.save
        end
        if saved
          recalculate_issue_ratio(@checklist_item)
          render_api_ok
        else
          render_validation_errors(@checklist_item)
        end
      }
    end
  end

  def done
    (render_403; return false) unless User.current.allowed_to?(:done_checklists, @project)

    with_issue_journal do
      @checklist_item.is_done = params[:is_done] == 'true'
      if @checklist_item.save
        recalculate_issue_ratio(@checklist_item)
        true
      end
    end
    respond_to do |format|
      format.js
      format.html { redirect_back fallback_location: issue_path(@checklist_item.issue) }
    end
  end

  private

  def find_issue_by_id
    @issue = Issue.visible.find(params[:issue_id])
    @project = @issue.project
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def find_checklist_item
    @checklist_item = Checklist.find(params[:id])
    @project = Issue.visible.find(@checklist_item.issue_id).project
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def with_issue_journal
    Checklist.transaction do
      item = @checklist_item
      item.lock! if item.persisted?
      source = item.issue
      raise ::Unauthorized unless source.project_id == @project.id
      before = item.history_label if item.persisted?
      next false unless yield

      after = item.history_label unless item.destroyed?
      if item.issue_id != source.id
        write_checklist_journal(source, before, nil)
        write_checklist_journal(item.issue, nil, after)
      else
        write_checklist_journal(source, before, after)
      end
      true
    end
  end

  def write_checklist_journal(issue, before, after)
    return if before == after
    journal = Journal.new(journalized: issue, user: User.current)
    Checklist.log_change(journal, before, after)
    journal.save!
  end

  def recalculate_issue_ratio(checklist_item)
    if (Setting.issue_done_ratio == 'issue_field') && RedmineChecklists.issue_done_ratio?
      Checklist.recalc_issue_done_ratio(checklist_item.issue.id)
      checklist_item.issue.reload
    end
  end
end
