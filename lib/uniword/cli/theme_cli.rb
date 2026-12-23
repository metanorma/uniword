# frozen_string_literal: true

require "thor"

module Uniword
  # Theme subcommands for Uniword CLI.
  #
  # Manages bundled and imported themes -- colors, fonts, and visual styling
  # that control document appearance.
  class ThemeCLI < Thor
    include CLIHelpers

    desc "list", "List all available bundled themes"
    long_desc <<~DESC
      Display all themes that are bundled with uniword.

      Examples:
        $ uniword theme list
        $ uniword theme list --verbose
    DESC
    option :verbose, aliases: "-v", desc: "Show detailed information", type: :boolean,
                     default: false
    def list
      themes = Themes::Theme.available_themes

      return report_no_themes if themes.empty?

      say "Available themes (#{themes.count}):", :green
      themes.each { |theme_name| print_theme_entry(theme_name) }
    end

    desc "import", "Import .thmx files to YAML theme library"
    long_desc <<~DESC
      Import Office theme (.thmx) files to YAML format for bundling with gem.

      Examples:
        $ uniword theme import
        $ uniword theme import --source themes/ --output data/themes
    DESC
    option :source, type: :string, default: "references/word-package/office-themes",
                    desc: "Source directory with .thmx files"
    option :output, type: :string, default: "data/themes",
                    desc: "Output directory for YAML files"
    option :verbose, aliases: "-v", desc: "Verbose output", type: :boolean,
                     default: false
    def import
      announce_import if options[:verbose]
      count = import_themes
      say "Successfully imported #{count} themes to #{options[:output]}/", :green
      list_imported_themes if options[:verbose]
    rescue StandardError => e
      say "Error importing themes: #{e.message}", :red
      exit 1
    end

    desc "apply INPUT OUTPUT", "Apply a theme to a document"
    long_desc <<~DESC
      Apply a theme to an existing document.

      You can apply either:
      - A bundled theme by name (e.g., 'meridian', 'corporate')
      - A .thmx theme file by path

      Examples:
        $ uniword theme apply input.docx output.docx --name atlas
        $ uniword theme apply input.docx output.docx --name atlas --variant 2
        $ uniword theme apply input.docx output.docx --file Atlas.thmx
    DESC
    option :name, type: :string,
                  desc: "Bundled theme name (e.g., meridian, corporate)"
    option :file, type: :string,
                  desc: "Path to .thmx theme file"
    option :variant, type: :string,
                     desc: "Theme variant (variant1, variant2, etc. or numeric 1, 2, etc.)"
    option :verbose, aliases: "-v", desc: "Verbose output", type: :boolean,
                     default: false
    def apply(input_path, output_path)
      validate_theme_selection!

      doc = load_theme_document(input_path)
      apply_theme_to(doc)
      print_applied_theme_details(doc) if options[:verbose]

      doc.save(output_path)
      say "Theme applied successfully to #{output_path}", :green
    rescue StandardError => e
      handle_error(e, verbose: options[:verbose])
    end

    desc "fonts INPUT OUTPUT", "Apply a bundled font scheme to a document"
    long_desc <<~DESC
      Replace the document theme's font scheme (major/minor fonts) while
      keeping colors and formats — the equivalent of Word's Design →
      Fonts gallery. Use --list to see available font schemes.

      Examples:
        $ uniword theme fonts input.docx output.docx --name carlito_sans
        $ uniword theme fonts --list
    DESC
    option :name, type: :string,
                  desc: "Bundled font scheme name (e.g., carlito_sans)"
    option :list, type: :boolean, default: false,
                  desc: "List available bundled font schemes"
    option :verbose, aliases: "-v", desc: "Verbose output", type: :boolean,
                     default: false
    def fonts(*args)
      run_scheme_command(:fonts, args)
    end

    desc "colors INPUT OUTPUT", "Apply a bundled color scheme to a document"
    long_desc <<~DESC
      Replace the document theme's color scheme while keeping fonts and
      formats — the equivalent of Word's Design → Colors gallery. Use
      --list to see available color schemes.

      Examples:
        $ uniword theme colors input.docx output.docx --name emerald
        $ uniword theme colors --list
    DESC
    option :name, type: :string,
                  desc: "Bundled color scheme name (e.g., emerald)"
    option :list, type: :boolean, default: false,
                  desc: "List available bundled color schemes"
    option :verbose, aliases: "-v", desc: "Verbose output", type: :boolean,
                     default: false
    def colors(*args)
      run_scheme_command(:colors, args)
    end

    desc "auto INPUT OUTPUT", "Auto-transition MS theme to Uniword equivalent"
    long_desc <<~DESC
      Detect the Microsoft Word theme in a document and automatically
      replace it with the corresponding Uniword theme.

      Examples:
        $ uniword theme auto ms_report.docx uniword_report.docx
        $ uniword theme auto input.docx output.docx --verbose
    DESC
    option :verbose, aliases: "-v", desc: "Verbose output", type: :boolean,
                     default: false
    def auto(input_path, output_path)
      say "Loading document #{input_path}...", :green if options[:verbose]

      doc = load_document(input_path)
      print_loaded_details(doc) if options[:verbose]
      report_transition_result(doc.auto_transition_theme)

      doc.save(output_path)
      say "Saved to #{output_path}", :green
    rescue StandardError => e
      handle_error(e, verbose: options[:verbose])
    end

    # Scheme-switching command configuration: loader, document method,
    # and output label per command kind.
    SCHEME_COMMANDS = {
      fonts: {
        loader: Resource::FontSchemeLoader,
        doc_method: :apply_font_scheme,
        label: "Font scheme",
      },
      colors: {
        loader: Resource::ColorSchemeLoader,
        doc_method: :apply_color_scheme,
        label: "Color scheme",
      },
    }.freeze
    Ractor.make_shareable(SCHEME_COMMANDS)

    private

    def run_scheme_command(kind, args)
      config = SCHEME_COMMANDS.fetch(kind)
      return list_schemes(config[:loader]) if options[:list]

      require_name!(:name, config[:loader])
      apply_scheme_to_file(config, args)
    rescue StandardError => e
      handle_error(e, verbose: options[:verbose])
    end

    def list_schemes(loader)
      loader.available_schemes.each { |s| say s }
    end

    def apply_scheme_to_file(config, (input_path, output_path))
      say "Loading document #{input_path}...", :green if options[:verbose]

      doc = load_document(input_path)
      doc.method(config[:doc_method]).call(options[:name])
      doc.save(output_path)
      say "#{config[:label]} '#{options[:name]}' applied to #{output_path}",
          :green
    end

    def require_name!(key, loader)
      return if options[key]

      say "Error: specify --name for a bundled scheme " \
          "(available: #{loader.available_schemes.join(', ')})", :red
      exit 1
    end

    def apply_theme_to(doc)
      if options[:name]
        apply_named_theme(doc)
      else
        apply_theme_from_file(doc)
      end
    rescue ArgumentError => e
      say "Error applying theme: #{e.message}", :red
      exit 1
    end

    def apply_named_theme(doc)
      if options[:verbose]
        say "Applying bundled theme '#{options[:name]}'...", :green
      end
      doc.apply_theme(options[:name], variant: options[:variant])
    end

    def apply_theme_from_file(doc)
      file = options[:file]
      unless File.exist?(file)
        say "Theme file not found: #{file}", :red
        exit 1
      end
      say "Applying theme from #{file}...", :green if options[:verbose]
      doc.apply_theme_file(file, variant: options[:variant])
    end

    def validate_theme_selection!
      unless options[:name] || options[:file]
        say "Error: Must specify either --name for bundled theme " \
            "or --file for .thmx file", :red
        exit 1
      end

      return unless options[:name] && options[:file]

      say "Error: Cannot specify both --name and --file", :red
      exit 1
    end

    def load_theme_document(input_path)
      say "Loading document #{input_path}...", :green if options[:verbose]
      doc = load_document(input_path)
      print_loaded_details(doc, paragraphs: true) if options[:verbose]
      doc
    end

    def print_loaded_details(doc, paragraphs: false)
      say "  Loaded document:", :cyan
      say "    Paragraphs: #{doc.paragraphs.count}" if paragraphs
      say "    Current theme: #{doc.theme&.name || 'None'}"
    end

    def print_applied_theme_details(doc)
      theme = doc.theme
      say "  Applied theme:", :cyan
      say "    Theme name: #{theme.name}"
      print_theme_fonts(theme)
      print_theme_variants(theme)
    end

    def print_theme_fonts(theme)
      say "    Colors: #{theme.color_scheme.colors.keys.join(', ')}"
      say "    Major font: #{theme.major_font}"
      say "    Minor font: #{theme.minor_font}"
    end

    def print_theme_variants(theme)
      return unless theme.variants.any?

      say "    Available variants: #{theme.variants.keys.join(', ')}"
    end

    def print_theme_entry(theme_name)
      if options[:verbose]
        print_theme_details(theme_name)
      else
        say "  - #{theme_name}"
      end
    end

    def print_theme_details(theme_name)
      friendly = Themes::Theme.load(theme_name)
      say "  #{theme_name}:", :cyan
      say "    Name: #{friendly.name}"
      say "    Colors: #{theme_color_count(friendly)}"
      say "    Variants: #{theme_variant_count(friendly)}"
    rescue StandardError => e
      say "  #{theme_name}: Error loading - #{e.message}", :red
    end

    def theme_color_count(theme)
      theme.color_scheme&.colors&.count || 0
    end

    def theme_variant_count(theme)
      theme.variants&.count || 0
    end

    def report_no_themes
      say "No bundled themes found.", :yellow
      say "Run 'uniword theme import' to import Office themes.", :yellow
    end

    def announce_import
      say "Importing themes from #{options[:source]}...", :green
    end

    def import_themes
      Themes::ThemeImporter.new.import_all(options[:source], options[:output])
    end

    def list_imported_themes
      themes = imported_theme_names
      say "\nAvailable themes:", :cyan
      themes.each { |name| say "  - #{name}" }
    end

    def imported_theme_names
      Dir.glob(File.join(options[:output], "*.yml")).map do |f|
        File.basename(f, ".yml")
      end.sort
    end

    def report_transition_result(result)
      unless result
        say "No matching Uniword theme found for this document's theme", :yellow
        return
      end

      say "Transitioned MS '#{result.ms_name}' to Uniword '#{result.uniword_slug}'", :green
      print_transition_details(result.uniword_slug) if options[:verbose]
    end

    def print_transition_details(slug)
      friendly = Themes::Theme.load(slug)
      say "  Uniword theme:", :cyan
      say "    Name: #{friendly.name}"
      say "    Major font: #{friendly.font_scheme.major_font}"
      say "    Minor font: #{friendly.font_scheme.minor_font}"
    end
  end
end
