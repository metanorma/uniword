# frozen_string_literal: true

require "lutaml/model"
# Theme, StylesConfiguration, NumberingConfiguration, Document are autoloaded via lib/uniword.rb

module Uniword
  module Ooxml
    # DOTX/DOTM Package - Word Template formats
    #
    # Represents .dotx (template) and .dotm (macro-enabled template) files.
    # Structure is identical to DOCX but used as document templates.
    # Templates often contain StyleSets and building blocks.
    #
    # This is the CORRECT OOP approach:
    # - ONE model class for the container
    # - Each XML part is a proper model attribute
    # - No serializer/deserializer anti-pattern
    #
    # @example Load template
    #   package = DotxPackage.from_file('template.dotx')
    #   package.core_properties.title = 'New Template Title'
    #   package.to_file('output.dotx')
    class DotxPackage < Lutaml::Model::Serializable
      # Core document metadata
      attribute :core_properties, CoreProperties

      # Extended application properties
      attribute :app_properties, AppProperties

      # Document theme
      attribute :theme, Uniword::Drawingml::Theme

      # Document styles configuration
      attribute :styles_configuration, Uniword::Wordprocessingml::StylesConfiguration

      # Document numbering configuration
      attribute :numbering_configuration, Uniword::Wordprocessingml::NumberingConfiguration

      # Document settings (word/settings.xml)
      attribute :settings, Uniword::Wordprocessingml::Settings

      # Document font table (word/fontTable.xml)
      attribute :font_table, Uniword::Wordprocessingml::FontTable

      # Document web settings (word/webSettings.xml)
      attribute :web_settings, Uniword::Wordprocessingml::WebSettings

      # Content types ([Content_Types].xml)
      attribute :content_types, Uniword::ContentTypes::Types

      # Package-level relationships (_rels/.rels)
      attribute :package_rels, Uniword::Ooxml::Relationships::PackageRelationships

      # Document-level relationships (word/_rels/document.xml.rels)
      attribute :document_rels, Uniword::Ooxml::Relationships::PackageRelationships

      # Footnotes (word/footnotes.xml)
      attribute :footnotes, Uniword::Wordprocessingml::Footnotes

      # Endnotes (word/endnotes.xml)
      attribute :endnotes, Uniword::Wordprocessingml::Endnotes

      # Load DOTX/DOTM package from file
      #
      # @param path [String] Path to .dotx or .dotm file
      # @return [Document] Loaded document (Generated::Wordprocessingml::DocumentRoot)
      def self.from_file(path)
        extractor = Infrastructure::ZipExtractor.new
        zip_content = extractor.extract(path)
        package = from_zip_content(zip_content)
        document = build_document(package)
        transfer_package_to_document(package, document)
        document
      end

      def self.build_document(package)
        if package.raw_document_xml
          Uniword::Wordprocessingml::DocumentRoot.from_xml(package.raw_document_xml)
        else
          Uniword::Wordprocessingml::DocumentRoot.new
        end
      end
      private_class_method :build_document

      def self.transfer_package_to_document(package, document)
        transfer_document_properties(package, document)
        transfer_document_configurations(package, document)
        transfer_document_relationships(package, document)
        transfer_document_notes(package, document)
      end
      private_class_method :transfer_package_to_document

      def self.transfer_document_properties(package, document)
        document.core_properties = package.core_properties if package.core_properties
        document.app_properties = package.app_properties if package.app_properties
        document.theme = package.theme if package.theme
      end
      private_class_method :transfer_document_properties

      def self.transfer_document_configurations(package, document)
        transfer_document_styles(package, document)
        transfer_document_settings(package, document)
      end
      private_class_method :transfer_document_configurations

      def self.transfer_document_styles(package, document)
        document.styles_configuration = package.styles_configuration if package.styles_configuration
        document.numbering_configuration = package.numbering_configuration if package.numbering_configuration
      end
      private_class_method :transfer_document_styles

      def self.transfer_document_settings(package, document)
        document.settings = package.settings if package.settings
        document.font_table = package.font_table if package.font_table
        document.web_settings = package.web_settings if package.web_settings
      end
      private_class_method :transfer_document_settings

      def self.transfer_document_relationships(package, document)
        document.document_rels = package.document_rels if package.document_rels
        document.content_types = package.content_types if package.content_types
        document.package_rels = package.package_rels if package.package_rels
      end
      private_class_method :transfer_document_relationships

      def self.transfer_document_notes(package, document)
        document.footnotes = package.footnotes if package.footnotes
        document.endnotes = package.endnotes if package.endnotes
      end
      private_class_method :transfer_document_notes

      # Create package from extracted ZIP content
      #
      # @param zip_content [Hash] Extracted ZIP files
      # @return [DotxPackage] Package object
      def self.from_zip_content(zip_content)
        package = new
        load_zip_metadata(package, zip_content)
        load_zip_styles(package, zip_content)
        load_zip_settings(package, zip_content)
        load_zip_relationships(package, zip_content)
        load_zip_document_rels(package, zip_content)
        load_zip_notes(package, zip_content)
        package.raw_document_xml = zip_content["word/document.xml"] if zip_content["word/document.xml"]
        package
      end

      def self.load_zip_metadata(package, zip_content)
        if (core = zip_content["docProps/core.xml"])
          package.core_properties = CoreProperties.from_xml(core)
        end

        if (app = zip_content["docProps/app.xml"])
          package.app_properties = AppProperties.from_xml(app)
        end

        if (theme = zip_content["word/theme/theme1.xml"])
          package.theme = Uniword::Drawingml::Theme.from_xml(theme)
        end
      end
      private_class_method :load_zip_metadata

      def self.load_zip_styles(package, zip_content)
        if (styles = zip_content["word/styles.xml"])
          package.styles_configuration = Uniword::Wordprocessingml::StylesConfiguration.from_xml(styles)
        end

        if (numbering = zip_content["word/numbering.xml"])
          package.numbering_configuration = Uniword::Wordprocessingml::NumberingConfiguration.from_xml(numbering)
        end
      end
      private_class_method :load_zip_styles

      def self.load_zip_settings(package, zip_content)
        if (settings = zip_content["word/settings.xml"])
          package.settings = Uniword::Wordprocessingml::Settings.from_xml(settings)
        end

        if (fonts = zip_content["word/fontTable.xml"])
          package.font_table = Uniword::Wordprocessingml::FontTable.from_xml(fonts)
        end

        if (web = zip_content["word/webSettings.xml"])
          package.web_settings = Uniword::Wordprocessingml::WebSettings.from_xml(web)
        end
      end
      private_class_method :load_zip_settings

      def self.load_zip_relationships(package, zip_content)
        if (types = zip_content["[Content_Types].xml"])
          package.content_types = Uniword::ContentTypes::Types.from_xml(types)
        end

        if (rels = zip_content["_rels/.rels"])
          package.package_rels = Uniword::Ooxml::Relationships::PackageRelationships.from_xml(rels)
        end
      end
      private_class_method :load_zip_relationships

      def self.load_zip_document_rels(package, zip_content)
        return unless (rels = zip_content["word/_rels/document.xml.rels"])

        package.document_rels = Uniword::Ooxml::Relationships::PackageRelationships.from_xml(rels)
      end
      private_class_method :load_zip_document_rels

      def self.load_zip_notes(package, zip_content)
        if (footnotes = zip_content["word/footnotes.xml"])
          package.footnotes = Uniword::Wordprocessingml::Footnotes.from_xml(footnotes)
        end

        if (endnotes = zip_content["word/endnotes.xml"])
          package.endnotes = Uniword::Wordprocessingml::Endnotes.from_xml(endnotes)
        end
      end
      private_class_method :load_zip_notes

      # Access raw document XML (for compatibility)
      attr_accessor :raw_document_xml

      # Get supported file extensions
      #
      # @return [Array<String>] Array of supported extensions
      def self.supported_extensions
        [".dotx", ".dotm"]
      end

      # Save document to file
      #
      # @param document [Document] The document to save (Generated::Wordprocessingml::DocumentRoot)
      # @param path [String] Output path
      # @param profile [Object, nil] Unused (DOCX reconciliation profile)
      # @param validate [Boolean, nil] Run the package integrity gate before
      #   writing; nil falls back to Uniword.configuration.validate_on_save
      # @return [void]
      # @raise [Uniword::ValidationError] when the gate is enabled and the
      #   generated package content is invalid
      def self.to_file(document, path, profile: nil, validate: nil)
        _ = profile # accepted for DocumentWriter API parity
        package = package_from_document(document)
        zip_content = package.to_zip_content
        add_required_files(zip_content)
        package.enforce_package_integrity(zip_content, validate)
        Infrastructure::ZipPackager.new.package(zip_content, path)
      end

      def self.package_from_document(document)
        package = new
        package.core_properties = document.core_properties || CoreProperties.new
        package.app_properties = document.app_properties || AppProperties.new
        package.theme = document.theme
        copy_document_configurations(package, document)
        package
      end
      private_class_method :package_from_document

      def self.copy_document_configurations(package, document)
        package.styles_configuration = document.styles_configuration
        package.numbering_configuration = document.numbering_configuration
        package.raw_document_xml = document.to_xml(encoding: "UTF-8")
      end
      private_class_method :copy_document_configurations

      # Save package to file
      #
      # @param path [String] Output path
      # @param validate [Boolean, nil] Run the package integrity gate before
      #   writing; nil falls back to Uniword.configuration.validate_on_save
      # @return [void]
      # @raise [Uniword::ValidationError] when the gate is enabled and the
      #   generated package content is invalid
      def to_file(path, validate: nil)
        zip_content = to_zip_content

        enforce_package_integrity(zip_content, validate)

        packager = Infrastructure::ZipPackager.new
        packager.package(zip_content, path)
      end

      # Write-time integrity gate: refuse invalid package content.
      #
      # DOTX is an OPC package like DOCX, so the same
      # Docx::PackageIntegrityChecker invariants apply.
      #
      # @api private
      # @param zip_content [Hash] File paths => content
      # @param validate [Boolean, nil] explicit override; nil reads policy
      # @return [void]
      # @raise [Uniword::ValidationError] listing all integrity issues
      def enforce_package_integrity(zip_content, validate)
        validate = Uniword.configuration.validate_on_save if validate.nil?
        return unless validate

        issues = Docx::PackageIntegrityChecker.new.check(zip_content)
        return if issues.empty?

        raise Uniword::ValidationError.new(self, integrity_messages(issues),
                                           issues: issues)
      end

      def integrity_messages(issues)
        issues.map do |issue|
          "#{issue.code} (#{issue.part}): #{issue.message}"
        end
      end

      # Generate ZIP content hash
      #
      # @return [Hash] File paths => content
      def to_zip_content
        content = {}
        add_metadata_entries(content)
        add_configuration_entries(content)
        add_document_entry(content)
        add_relationship_entries(content)
        add_notes_entries(content)
        content
      end

      def add_metadata_entries(content)
        add_entry(content, "docProps/core.xml", core_properties, format: :prefixless)
        add_entry(content, "docProps/app.xml", app_properties, format: :prefixless)
        add_entry(content, "word/theme/theme1.xml", theme)
      end

      def add_configuration_entries(content)
        add_entry(content, "word/styles.xml", styles_configuration)
        add_entry(content, "word/numbering.xml", numbering_configuration)
        add_entry(content, "word/settings.xml", settings)
        add_entry(content, "word/fontTable.xml", font_table)
        add_entry(content, "word/webSettings.xml", web_settings)
      end

      def add_document_entry(content)
        if @document
          content["word/document.xml"] = @document.to_xml(encoding: "UTF-8")
        elsif @raw_document_xml
          content["word/document.xml"] = @raw_document_xml
        end
      end

      def add_relationship_entries(content)
        add_entry(content, "[Content_Types].xml", content_types, format: :declaration)
        add_entry(content, "_rels/.rels", package_rels, format: :declaration)
        add_entry(content, "word/_rels/document.xml.rels", document_rels,
                  format: :declaration)
      end

      def add_notes_entries(content)
        add_entry(content, "word/footnotes.xml", footnotes)
        add_entry(content, "word/endnotes.xml", endnotes)
      end

      def add_entry(content, path, part, format: :utf8)
        return unless part

        content[path] = serialize_part(part, format)
      end

      def serialize_part(part, format)
        case format
        when :declaration
          part.to_xml(declaration: true)
        when :prefixless
          part.to_xml(encoding: "UTF-8", prefix: false)
        else
          part.to_xml(encoding: "UTF-8")
        end
      end

      # Add required OOXML files for a valid DOTX/DOTM package
      #
      # @param zip_content [Hash] The ZIP content hash
      # @return [void]
      def self.add_required_files(zip_content)
        ensure_content_types_file(zip_content)
        ensure_package_rels_file(zip_content)
        ensure_document_rels_file(zip_content)
      end
      private_class_method :add_required_files

      def self.ensure_content_types_file(zip_content)
        return if zip_content["[Content_Types].xml"]

        zip_content["[Content_Types].xml"] =
          Uniword::ContentTypes.generate.to_xml(declaration: true)
      end
      private_class_method :ensure_content_types_file

      def self.ensure_package_rels_file(zip_content)
        return if zip_content["_rels/.rels"]

        zip_content["_rels/.rels"] =
          Uniword::Ooxml::Relationships::PackageRelationships.generate_package_rels.to_xml(declaration: true)
      end
      private_class_method :ensure_package_rels_file

      def self.ensure_document_rels_file(zip_content)
        return if zip_content["word/_rels/document.xml.rels"]

        zip_content["word/_rels/document.xml.rels"] =
          Uniword::Ooxml::Relationships::Relationships.generate_document_rels.to_xml(declaration: true)
      end
      private_class_method :ensure_document_rels_file
    end
  end
end
