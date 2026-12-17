# frozen_string_literal: true

require "thor"

module Uniword
  # Word Resources subcommands for Uniword CLI.
  #
  # Exports raw Word resources (.thmx themes, .dotx stylesets) from a
  # local Microsoft Word installation to a target directory.
  class ResourcesCLI < Thor
    include CLIHelpers

    desc "export OUTPUT_DIR",
         "Export Word resources from local Microsoft Word installation"
    long_desc <<~DESC
      Export raw Word resources (.thmx themes, .dotx stylesets) from the
      local Microsoft Word installation to a target directory.

      Examples:
        $ uniword resources export output/ --word-app "/Applications/Microsoft Word.app"
    DESC
    option :verbose, aliases: "-v", desc: "Verbose output", type: :boolean,
                     default: false
    option :word_app, aliases: "-w", desc: "Path to Microsoft Word.app", type: :string,
                      required: true, banner: "PATH"
    def export(output_dir)
      word_app_path = options[:word_app]
      validate_word_app(word_app_path)
      resources_path = File.join(word_app_path, "Contents", "Resources")
      output_base = output_dir || "uniword-private/word-resources"
      export_all(resources_path, output_base)
      say "\nWord resources exported to #{output_base}", :green
    rescue StandardError => e
      say "Error: #{e.message}", :red
      exit 1
    end

    private

    def export_all(resources_path, output_base)
      export_office_themes(resources_path, output_base)
      export_quick_styles(resources_path, output_base)
      export_document_elements(resources_path, output_base)
      export_citation_styles(resources_path, output_base)
      export_theme_colors(resources_path, output_base)
      export_theme_fonts(resources_path, output_base)
    end

    def validate_word_app(path)
      abort_with("--word-app is required") unless path
      abort_with("Microsoft Word not found at: #{path}") unless File.exist?(path)
      return if File.directory?(path)

      abort_with("#{path} is not a directory (expected path to Microsoft Word.app)")
    end

    def abort_with(message)
      say message, :red
      exit 1
    end

    def export_office_themes(resources_path, output_base)
      themes_path = File.join(resources_path, "Office Themes")
      unless Dir.exist?(themes_path)
        return say("No themes found in Word installation",
                   :yellow)
      end

      themes_dir = File.join(output_base, "office-themes")
      count = copy_glob("#{themes_path}/*.thmx", themes_dir)
      say "Exported #{count} themes to #{themes_dir}", :green
    end

    def export_quick_styles(resources_path, output_base)
      stylesets_path = File.join(resources_path, "QuickStyles")
      unless Dir.exist?(stylesets_path)
        return say("No QuickStyles found in Word installation",
                   :yellow)
      end

      styles_dir = File.join(output_base, "quick-styles")
      count = copy_glob("#{stylesets_path}/*.dotx", styles_dir)
      say "Exported #{count} stylesets to #{styles_dir}", :green
    end

    def export_document_elements(resources_path, output_base)
      elements_dir = File.join(output_base, "document-elements")
      totals = { languages: 0, elements: 0 }
      Dir.glob("#{resources_path}/*.lproj").each do |lproj|
        count = export_lproj_elements(lproj, elements_dir)
        next unless count

        totals[:languages] += 1
        totals[:elements] += count
      end
      report_document_elements(totals, elements_dir)
    end

    def export_lproj_elements(lproj, elements_dir)
      doc_elements_path = File.join(lproj, "Document Elements")
      return nil unless Dir.exist?(doc_elements_path)

      lproj_name = File.basename(lproj, ".lproj")
      lproj_elements_dir = File.join(elements_dir, lproj_name)
      FileUtils.mkdir_p(lproj_elements_dir)
      files = Dir.glob("#{doc_elements_path}/*.dotx")
      files.each { |dotx| copy_lproj_file(dotx, lproj_name, lproj_elements_dir) }
      files.count
    end

    def copy_lproj_file(dotx, lproj_name, elements_dir)
      FileUtils.cp(dotx, elements_dir)
      say "  #{lproj_name}: #{File.basename(dotx)}" if options[:verbose]
    end

    def report_document_elements(totals, elements_dir)
      if totals[:elements].positive?
        say "Exported #{totals[:elements]} document elements from " \
            "#{totals[:languages]} languages to #{elements_dir}",
            :green
      else
        say "No Document Elements found in Word installation", :yellow
      end
    end

    def export_citation_styles(resources_path, output_base)
      path = File.join(resources_path, "Style")
      unless Dir.exist?(path)
        return say("No citation styles found in Word installation",
                   :yellow)
      end

      dir = File.join(output_base, "citation-styles")
      count = copy_glob("#{path}/*.xsl", dir)
      say "Exported #{count} citation styles to #{dir}", :green
    end

    def export_theme_colors(resources_path, output_base)
      path = File.join(resources_path, "Office Themes", "Theme Colors")
      unless Dir.exist?(path)
        return say("No theme colors found in Word installation",
                   :yellow)
      end

      dir = File.join(output_base, "theme-colors")
      count = copy_glob("#{path}/*.xml", dir)
      say "Exported #{count} theme colors to #{dir}", :green
    end

    def export_theme_fonts(resources_path, output_base)
      path = File.join(resources_path, "Office Themes", "Theme Fonts")
      unless Dir.exist?(path)
        return say("No theme fonts found in Word installation",
                   :yellow)
      end

      dir = File.join(output_base, "theme-fonts")
      count = copy_glob("#{path}/*.xml", dir)
      say "Exported #{count} theme fonts to #{dir}", :green
    end

    def copy_glob(pattern, dest_dir)
      FileUtils.mkdir_p(dest_dir)
      files = Dir.glob(pattern)
      files.each do |f|
        FileUtils.cp(f, dest_dir)
        say "  Copied #{File.basename(f)}" if options[:verbose]
      end
      files.count
    end
  end
end
