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

module RedmineChecklists
  module Patches
    module IssuesHelperPatch
      def details_to_strings(details, no_html = false, options = {})
        # Keep the stored labels unchanged for the REST API. Sections and
        # unfamiliar formats continue through Redmine's standard renderer.
        item_lines = []
        details = details.reject do |detail|
          next false unless detail.property == 'attr' && detail.prop_key == 'checklist_change'
          project = @issue&.project || detail.journal.project
          next true unless User.current.allowed_to?(:view_checklists, project)

          lines = checklist_change_lines(detail.old_value, detail.value, no_html)
          next false unless lines
          item_lines.concat(lines)
          true
        end

        custom_field_checklist_ids = (@issue&.available_custom_fields || []).select { |cf| cf.field_format == 'checklist' }.pluck(:id)
        details_checklist, details_other = details.partition{ |x| x.prop_key == 'checklist' || custom_field_checklist_ids.include?(x.prop_key.to_i) }
        if @issue.nil? || !User.current.allowed_to?(:view_checklists, @issue.try(:project), global: @issue.present?)
          return item_lines + super(details_other, no_html, options)
        end

        legacy_lines = details_checklist.map do |detail|
          result = []
          diff = Hash.new([])

          if detail.custom_field.present?
            item_name = { name: detail.custom_field.name, section: l(:custom_field_checklist_section, custom_field_name: detail.custom_field.name) }
          else
            item_name = { name: l(:label_checklist_item), section: l(:label_checklist_item) }
          end


          if Checklist.old_format?(detail)
            result << "<b>#{item_name[:name]}</b> #{l(:label_checklist_changed_from)} #{ERB::Util.h detail.old_value} #{l(:label_checklist_changed_to)} #{ERB::Util.h detail.value}"
          else
            diff = custom_field_checklist_ids.include?(detail.prop_key.to_i) ? JournalCustomFieldChecklistHistory.new(detail.old_value, detail.value).diff : JournalChecklistHistory.new(detail.old_value, detail.value).diff
          end

          checklist_item_label = lambda do |item|
            item[:is_section] ? item_name[:section] : item_name[:name]
          end

          if diff[:done].any?
            diff[:done].each do |item|
              result << "<b>#{ERB::Util.h item_name[:name]}</b> <input type='checkbox' class='checklist-checkbox' #{item.is_done ? 'checked' : '' } disabled> <i>#{ERB::Util.h item[:subject]}</i> #{ERB::Util.h l(:label_checklist_done)}"
            end
          end

          if diff[:undone].any?
            diff[:undone].each do |item|
              result << "<b>#{ERB::Util.h item_name[:name]}</b> <input type='checkbox' class='checklist-checkbox' #{item.is_done ? 'checked' : '' } disabled> <i>#{ERB::Util.h item[:subject]}</i> #{ERB::Util.h l(:label_checklist_undone)}"
            end
          end

          result = result.join('</li><li>').html_safe
          result = nil if result.blank?
          if result && no_html
            result = result.gsub(/<\/li><li>/, "\n")
            result = result.gsub(/<input type='checkbox' class='checklist-checkbox'[^c^>]*checked[^>]*>/, '[x]')
            result = result.gsub(/<input type='checkbox' class='checklist-checkbox'[^c^>]*>/, '[ ]')
            result = result.gsub(/<[^>]*>/, '')
            result = CGI.unescapeHTML(result)
          end
          result
        end.compact
        item_lines + legacy_lines + super(details_other, no_html, options)
      end

      private

      def checklist_change_lines(before, after, plain)
        pattern = /\A([☐☑]) (.*)\z/m
        old_item = pattern.match(before.to_s)
        new_item = pattern.match(after.to_s)
        return if (before.present? && !old_item) || (after.present? && !new_item)
        return unless old_item || new_item

        unless old_item && new_item
          action = old_item ? :removed : :added
          return [checklist_message(action, plain, subject: (old_item || new_item)[2])]
        end

        lines = []
        if old_item[2] != new_item[2]
          lines << checklist_message(:renamed, plain, before: old_item[2], after: new_item[2])
        end
        if old_item[1] != new_item[1]
          lines << checklist_message(:toggled, plain, subject: new_item[2],
                                     before: old_item[1] == '☑' ? 'True' : 'False',
                                     after: new_item[1] == '☑' ? 'True' : 'False')
        end
        lines
      end

      def checklist_message(action, plain, values)
        noun = [:added, :removed].include?(action) ? :item : :item_genitive
        label = l("checklist_history.#{noun}")
        # Only trusted translation templates contain markup. Escape every
        # user-supplied value through content_tag before marking the result safe.
        fields = values.transform_values { |value| plain ? value : content_tag(:em, value) }
        fields[:item] = plain ? label : content_tag(:strong, label)
        message = l("checklist_history.#{action}", fields)
        plain ? message : message.html_safe
      end
    end
  end
end

IssuesHelper.prepend(RedmineChecklists::Patches::IssuesHelperPatch)

# Protect both the original snapshot format and individual changes, including
# callers of visible_details such as the Redmine issue API.
module RedmineChecklists
  module Patches
    module JournalVisibility
      def visible_details(user = User.current)
        super.reject do |detail|
          detail.property == 'attr' && %w[checklist checklist_change].include?(detail.prop_key) &&
            !user.allowed_to?(:view_checklists, project)
        end
      end
    end
  end
end

Journal.prepend(RedmineChecklists::Patches::JournalVisibility)
