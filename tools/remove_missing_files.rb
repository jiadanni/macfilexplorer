#!/usr/bin/env ruby
# frozen_string_literal: true

require 'xcodeproj'

project_path = 'MacFileExplorer.xcodeproj'
auto_confirm = ARGV.delete('--yes') || ARGV.delete('-y')
files_to_remove = ARGV

if files_to_remove.empty?
  warn "Usage: ruby tools/remove_missing_files.rb [--yes] <file1> <file2> ..."
  exit 1
end

project = Xcodeproj::Project.open(project_path)
target = project.targets.first

matched_refs = []
files_to_remove.each do |query|
  normalized = query.sub(%r{\A\./}, '')
  exact_matches = project.files.select do |f|
    next false unless f.path

    f.path == normalized || File.basename(f.path) == normalized
  end

  if exact_matches.empty?
    warn "No exact match found for: #{query}"
  else
    matched_refs.concat(exact_matches)
  end
end

matched_refs.uniq!

if matched_refs.empty?
  puts "No files found to remove."
  exit 0
end

puts "Matched #{matched_refs.size} file reference(s):"
matched_refs.each { |ref| puts "  - #{ref.path}" }

unless auto_confirm
  print "Remove these references from #{project_path}? [y/N] "
  answer = $stdin.gets&.strip&.downcase
  unless answer == 'y' || answer == 'yes'
    puts "Aborted."
    exit 0
  end
end

matched_refs.each do |file_ref|
  target.build_phases.each do |phase|
    phase.remove_file_reference(file_ref) if phase.respond_to?(:remove_file_reference)
  end
  file_ref.remove_from_project
end

project.save
puts "Successfully removed #{matched_refs.size} file reference(s) from #{project_path}."
