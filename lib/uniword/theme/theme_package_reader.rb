# frozen_string_literal: true

module Uniword
  module Themes
    # Reads and extracts .thmx theme package files
    #
    # .thmx files are ZIP archives containing PowerPoint theme definitions
    # with optional variant packages. The actual Word theme is nested at
    # theme/theme/theme1.xml (not theme/theme1.xml as initially expected).
    #
    # @example Extract a theme package
    #   reader = ThemePackageReader.new
    #   files = reader.extract('Atlas.thmx')
    #   base_theme_xml = files[:base]
    #   variant_themes = files[:variants]
    class ThemePackageReader
      # Extract theme files from .thmx package
      #
      # @param path [String] Path to .thmx file
      # @return [Hash] Extracted theme data
      #   - :base => Base theme XML content (from theme/theme/theme1.xml)
      #   - :variants => Hash of variant_id => variant theme XML content
      #   - :variant_manager => Variant manager XML (if present)
      #   - :media => Hash of filename => MediaFile objects
      # @raise [ArgumentError] if file is invalid or missing required theme
      def extract(path)
        content = Infrastructure::ZipExtractor.new.extract(path)

        {
          base: fetch_base_theme(content),
          variants: extract_variants(content),
          variant_manager: content["themeVariants/themeVariantManager.xml"],
          media: extract_media_files(content),
        }
      end

      def fetch_base_theme(content)
        content["theme/theme/theme1.xml"] ||
          raise(ArgumentError,
                "Invalid theme package: missing theme/theme/theme1.xml")
      end

      private

      # Extract variant themes from package
      #
      # @param content [Hash] All extracted files from .thmx
      # @return [Hash] variant_id => theme XML content
      def extract_variants(content)
        variants = {}

        content.each_key do |file_path|
          # Match pattern: themeVariants/variant{N}/theme/theme/theme1.xml
          next unless file_path =~ %r{^themeVariants/variant(\d+)/theme/theme/theme1\.xml$}

          variant_id = "variant#{Regexp.last_match(1)}"
          variants[variant_id] = content[file_path]
        end

        variants
      end

      # Extract media files from package
      #
      # Extracts images and other media from theme/media/ directory
      # Returns MediaFile objects for proper encapsulation
      #
      # @param content [Hash] All extracted files from .thmx
      # @return [Hash] filename => MediaFile object
      def extract_media_files(content)
        media = {}
        content.each_key do |file_path|
          match = file_path.match(%r{^theme/media/(.+)$})
          next unless match

          media[match[1]] = media_file(match[1], content, file_path)
        end
        media
      end

      def media_file(filename, content, file_path)
        MediaFile.new(
          filename: filename,
          content: content[file_path],
          source_path: file_path,
        )
      end
    end
  end
end
