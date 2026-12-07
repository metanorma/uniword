# frozen_string_literal: true

require "pathname"
require "set"

module Uniword
  module Assembly
    # Copies explicit section header/footer references between DOCX packages.
    # Missing references retain Word's inheritance semantics. Document-wide
    # settings (such as evenAndOddHeaders), styles and body content are the
    # caller's responsibility.
    #
    # @example Attach an imported section to its final paragraph
    #   importer = SectionImporter.new(source: source, target: target)
    #   paragraph.properties.section_properties = importer.import(sect_pr)
    class SectionImporter
      # @param source [Docx::Package] package owning the source section
      # @param target [Docx::Package] destination package with a document
      def initialize(source:, target:)
        @source = source
        @target = target
      end

      # Import the referenced parts and return an independent section model.
      # Header/footer-local relationship IDs are preserved in their new scopes;
      # document relationship IDs and internal image targets are reassigned.
      # No parts are installed if a dependency cannot be copied.
      #
      # @param section_properties [Wordprocessingml::SectionProperties]
      # @return [Wordprocessingml::SectionProperties] ready to attach to a
      #   paragraph, or to the body for the final section
      # @raise [ArgumentError] for missing parts or unsupported internal
      #   dependencies other than images
      def import(section_properties)
        section = copy_model(section_properties)
        @paths = occupied_paths
        @parts = {}
        @raw_parts = {}
        @images = {}
        @image_parts = []
        %i[header footer].each do |kind|
          section.public_send(:"#{kind}_references").each do |reference|
            key = [kind, reference.r_id.to_s]
            @parts[key] ||= copy_part(kind, reference)
          end
        end
        install_parts(section)
        section
      end

      private

      def copy_model(model)
        model.class.from_xml(model.to_xml)
      end

      def copy_part(kind, reference)
        source = @source.document.header_footer_parts.find do |part|
          part.kind == kind && part.r_id.to_s == reference.r_id.to_s
        end
        unless source&.content
          raise ArgumentError, "Missing #{kind} part: #{reference.r_id}"
        end

        path = next_path("word/#{kind}", ".xml")
        copy_relationships(source.path, path)
        Docx::HeaderFooterPart.new(
          kind: kind, type: reference.type, loaded: true,
          target: path.delete_prefix("word/"),
          rel_type: source.rel_type, content_type: source.content_type,
          content: copy_model(source.serializable_content)
        )
      end

      def copy_relationships(source_path, target_path)
        raw = @source.raw_parts[rels_path(source_path)]
        return unless raw

        rels = Ooxml::Relationships::PackageRelationships.from_xml(raw.content)
        rels.relationships.each do |rel|
          next if rel.target_mode == "External"

          unless rel.type.to_s ==
              Ooxml::PartRegistry.find_by_key(:image).rel_type
            raise ArgumentError,
                  "Unsupported header/footer dependency: #{rel.type}"
          end

          path = resolve_path(source_path, rel.target)
          image_path = @images[path] ||= copy_image(path)
          rel.target = Pathname.new(image_path).relative_path_from(
            Pathname.new(File.dirname(target_path)),
          ).to_s
        end
        path = rels_path(target_path)
        @raw_parts[path] = Docx::RawPart.new(
          path: path, content: rels.to_xml,
          content_type: Ooxml::PartRegistry.find_by_key(:rels).content_type
        )
      end

      def copy_image(path)
        image = @source.document.image_parts.values.find do |part|
          part.path == path
        end || @source.raw_parts[path]
        unless image&.content && image.content_type
          raise ArgumentError, "Missing header/footer image: #{path}"
        end

        target_path = next_path("word/media/section_image", File.extname(path))
        @image_parts << Docx::ImagePart.new(
          target: target_path.delete_prefix("word/"),
          data: image.content.dup,
          content_type: image.content_type,
        )
        target_path
      end

      def install_parts(section)
        @target.prepare_allocator
        @target.document_rels ||=
          Ooxml::Relationships::PackageRelationships.new
        @parts.each_value do |part|
          install_relationship(part)
          @target.document.header_footer_parts << part
        end
        @image_parts.each do |part|
          install_relationship(part)
          @target.document.image_parts[part.r_id] = part
        end
        @raw_parts.each { |path, part| @target.raw_parts[path] = part }
        %i[header footer].each do |kind|
          section.public_send(:"#{kind}_references").each do |reference|
            reference.r_id = @parts.fetch([kind, reference.r_id.to_s]).r_id
          end
        end
      end

      def install_relationship(part)
        part.r_id = @target.allocator.alloc_rid(target: part.target,
                                                type: part.rel_type)
        @target.document_rels.relationships <<
          Ooxml::Relationships::PackageRelationship.new(
            id: part.r_id, target: part.target, type: part.rel_type,
          )
      end

      def occupied_paths
        paths = @target.raw_parts.keys + (@target.raw_xml_parts || {}).keys
        paths.concat(@target.document.header_footer_parts.map(&:path))
        paths.concat(@target.document.image_parts.values.map(&:path))
        @target.document_rels&.relationships&.each do |rel|
          next if rel.target_mode == "External"

          paths << resolve_path("word/document.xml", rel.target)
        end
        paths.compact.to_set
      end

      def next_path(prefix, extension)
        number = 1
        number += 1 while @paths.include?("#{prefix}#{number}#{extension}") ||
            @paths.include?(rels_path("#{prefix}#{number}#{extension}"))
        path = "#{prefix}#{number}#{extension}"
        @paths << path
        path
      end

      def rels_path(path)
        "#{File.dirname(path)}/_rels/#{File.basename(path)}.rels"
      end

      def resolve_path(owner, target)
        path = if target.start_with?("/")
                 target.delete_prefix("/")
               else
                 File.join(File.dirname(owner), target)
               end
        normalized = Pathname.new(path).cleanpath.to_s
        if normalized == ".." || normalized.start_with?("../")
          raise ArgumentError, "Relationship escapes package: #{target}"
        end

        normalized
      end
    end
  end
end
