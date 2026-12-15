# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates image/media references.
      #
      # DOC-050: Image relationship targets exist in word/media/
      # DOC-051: Image content types match file extensions
      # DOC-052: blip embed references resolve to image parts
      class ImagesRule < Base
        R_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        A_NS = "http://schemas.openxmlformats.org/drawingml/2006/main"

        IMAGE_TYPES = %w[
          image/png image/jpeg image/gif image/tiff
          image/bmp image/svg+xml image/emf image/wmf
        ].freeze

        def code = "DOC-050"
        def category = :images
        def severity = "error"

        def applicable?(context)
          context.part_exists?("word/document.xml")
        end

        def check(context)
          issues = []
          rels = context.relationships
          rels_by_id = rels.to_h { |r| [r[:id], r] }
          image_rels = rels.select { |r| r[:type]&.include?("image") }

          check_image_targets(context, image_rels, issues)
          check_image_content_types(context, image_rels, issues)
          check_blip_refs(context, rels_by_id, issues)

          issues
        end

        private

        def check_image_targets(context, image_rels, issues)
          image_rels.each do |rel|
            target = rel[:target]
            next unless target

            target_path = media_target_path(target)
            next if context.part_exists?(target_path)

            issues << missing_image_issue(target_path)
          end
        end

        def missing_image_issue(target_path)
          issue(
            "Image target '#{target_path}' not found in package",
            part: "word/_rels/document.xml.rels",
            suggestion: "Add the image file '#{target_path}' to the " \
                        "package, or remove the relationship.",
          )
        end

        def media_target_path(target)
          target.start_with?("/") ? target[1..] : "word/#{target}"
        end

        def check_image_content_types(context, image_rels, issues)
          ct = context.content_types
          image_rels.each do |rel|
            target = rel[:target]
            next unless target

            ext = File.extname(target)[1..]
            next unless ext

            declared = declared_content_type(ct, target, ext)
            next unless non_image_content_type?(declared, ext)

            issues << non_image_content_type_issue(ext, declared)
          end
        end

        def declared_content_type(content_types, target, ext)
          content_types[ext] || content_types["/#{media_target_path(target)}"]
        end

        def non_image_content_type?(declared, ext)
          return false unless declared

          IMAGE_TYPES.none? { declared.include?(ext.upcase) }
        end

        def non_image_content_type_issue(ext, declared)
          issue(
            "Image extension '.#{ext}' has non-image content type: #{declared}",
            code: "DOC-051",
            severity: "warning",
            part: "[Content_Types].xml",
            suggestion: "Set the content type for '.#{ext}' to an image " \
                        "MIME type (e.g., image/#{ext}).",
          )
        end

        def check_blip_refs(context, rels_by_id, issues)
          raw = context.part_raw("word/document.xml")
          return unless raw

          Moxml.parse(raw).xpath("//a:blip", "a" => A_NS).each do |blip|
            embed = blip_embed(blip)
            next unless embed
            next if rels_by_id[embed]

            issues << missing_blip_issue(embed)
          end
        end

        def blip_embed(blip)
          blip["r:embed"] ||
            blip.attributes.find { |a| a.name == "embed" }&.value
        end

        def missing_blip_issue(embed)
          issue(
            "blip r:embed='#{embed}' not found in relationships",
            code: "DOC-052",
            part: "word/document.xml",
            suggestion: "Add a relationship for r:id='#{embed}' " \
                        "pointing to the image.",
          )
        end
      end
    end
  end
end
