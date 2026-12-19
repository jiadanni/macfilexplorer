#!/usr/bin/env ruby
# frozen_string_literal: true

require 'xcodeproj'

project_path = 'MacFileExplorer.xcodeproj'
project = Xcodeproj::Project.open(project_path)

def print_group(group, level = 0)
  indent = '  ' * level
  puts "#{indent}- #{group.display_name} (#{group.isa}, Path: #{group.path}, SourceTree: #{group.source_tree})"
  return unless group.respond_to?(:children)

  group.children.each do |child|
    if child.isa == 'PBXGroup'
      print_group(child, level + 1)
    elsif child.isa == 'PBXFileSystemSynchronizedRootGroup'
      puts "#{indent}  * [Folder-Synced] #{child.display_name} (Path: #{child.path})"
    else
      puts "#{indent}  * #{child.display_name} (Path: #{child.path})"
    end
  end
end

app_group = project.main_group['MacFileExplorer']
if app_group
  print_group(app_group)
else
  warn 'MacFileExplorer group not found'
  exit 1
end
