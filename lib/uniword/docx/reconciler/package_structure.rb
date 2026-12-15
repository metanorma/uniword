# frozen_string_literal: true

module Uniword
  module Docx
    class Reconciler
      # Package-level consistency enforcement.
      #
      # Rebuilds content types and relationships for standard parts,
      # preserving non-standard entries from the source document.
      # All part metadata (paths, content types, rel types) comes from
      # Ooxml::PartRegistry; this module only declares which parts go
      # where, in which order.
      module PackageStructure
        # Relationship types for parts we don't model or serialize.
        # Exception: stylesWithEffects is a Microsoft extension never
        # written by uniword, so it is not in Ooxml::PartRegistry.
        UNSUPPORTED_REL_TYPES = Set[
          "http://schemas.microsoft.com/office/2007/relationships/stylesWithEffects",
        ].freeze

        # Rel types that belong in package-level _rels/.rels, not document.xml.rels.
        PACKAGE_LEVEL_REL_TYPES =
          Ooxml::PartRegistry.package_rel_types.to_set.freeze

        # Standard package-level parts, in _rels/.rels emission order.
        PACKAGE_REL_PARTS = %i[document core_properties app_properties].freeze

        def reconcile_content_types
          content_types = package.content_types
          return unless content_types

          rebuild_content_type_defaults(content_types)
          order_content_type_overrides(content_types)
        end

        def rebuild_content_type_defaults(content_types)
          content_types.defaults = %i[rels xml].map do |key|
            defn = Ooxml::PartRegistry.find_by_key(key)
            Uniword::ContentTypes::Default.new(
              extension: defn.extension,
              content_type: defn.content_type,
            )
          end
        end

        # Standard overrides first (registry order), source-only
        # entries for non-standard parts after.
        def order_content_type_overrides(content_types)
          standard = content_type_overrides_for_present_parts
          content_types.overrides =
            standard + preserved_overrides(content_types, standard)

          record_fix(FixCodes::CONTENT_TYPES_ASSEMBLED,
                     "Rebuilt content types for standard parts",
                     part: "[Content_Types].xml")
        end

        def preserved_overrides(content_types, standard)
          standard_parts = standard.to_set(&:part_name)
          content_types.overrides.reject do |o|
            standard_parts.include?(o.part_name)
          end
        end

        def reconcile_package_rels
          rels = package.package_rels
          return unless rels

          kept = deduplicated_existing_rels(rels)
          append_missing_package_rels(kept)

          rels.relationships = kept
          record_fix(FixCodes::RELATIONSHIPS_ASSEMBLED,
                     "Assembled package relationships (preserve-first)",
                     part: "_rels/.rels")
        end

        # Preserve-first: existing rels keep their position and rId;
        # only genuinely missing standard parts are appended, with
        # rIds allocated by the allocator (seeded from these rels).
        # A later rel whose rId duplicates an already-kept one is
        # dropped — duplicates are impossible by construction.
        def deduplicated_existing_rels(rels)
          kept = []
          seen_ids = Set.new
          rels.relationships.each do |rel|
            next if rel.id && seen_ids.include?(rel.id)

            kept << rel
            seen_ids << rel.id if rel.id
          end
          kept
        end

        def append_missing_package_rels(kept)
          kept_targets = kept.to_set(&:target)
          PACKAGE_REL_PARTS.each do |key|
            defn = Ooxml::PartRegistry.find_by_key(key)
            next if kept_targets.include?(defn.target)

            kept << build_rel(
              allocator.alloc_rid(target: defn.target, type: defn.rel_type,
                                  scope: :package),
              defn.rel_type, defn.target
            )
          end
        end

        def reconcile_document_rels
          rels = package.document_rels
          return unless rels

          assemble_document_rels(rels, document_rel_defs)
        end

        private

        # [PartDefinition, package part] pairs for document-level parts
        # that must carry a relationship when present, in emission order.
        def document_rel_defs
          standard_document_rel_defs + notes_document_rel_defs +
            optional_document_rel_defs
        end

        # The five core document-level parts, in emission order;
        # absent parts are filtered at append time, not here.
        def standard_document_rel_defs
          [
            [Ooxml::PartRegistry.find_by_key(:styles), package.styles],
            [Ooxml::PartRegistry.find_by_key(:settings), package.settings],
            [Ooxml::PartRegistry.find_by_key(:web_settings),
             package.web_settings],
            [Ooxml::PartRegistry.find_by_key(:font_table),
             package.font_table],
            [Ooxml::PartRegistry.find_by_key(:theme), package.theme],
          ]
        end

        def notes_document_rel_defs
          [
            [Ooxml::PartRegistry.find_by_key(:numbering), package.numbering],
            [Ooxml::PartRegistry.find_by_key(:footnotes), package.footnotes],
            [Ooxml::PartRegistry.find_by_key(:endnotes), package.endnotes],
            [Ooxml::PartRegistry.find_by_key(:comments), package.comments],
          ]
        end

        # The bibliography part only when the document carries sources.
        def optional_document_rel_defs
          sources = package.document&.bibliography_sources
          return [] unless sources

          [[Ooxml::PartRegistry.find_by_key(:bibliography), sources]]
        end

        # Preserve-first assembly: existing relationships keep their
        # position and rId (the allocator was seeded from them), new
        # standard parts and new allocator-registered entries (images,
        # hyperlinks, headers/footers added at build time) are appended
        # with freshly allocated ids. No renumbering, ever.
        def assemble_document_rels(rels, defs)
          alloc = allocator
          register_auxiliary_part_rels(alloc)
          kept = kept_existing_relationships(rels, alloc)
          kept_targets = kept.to_set(&:target)

          append_missing_standard_rels(kept, kept_targets, defs, alloc)
          append_allocator_rels(kept, kept_targets, alloc)

          rels.relationships = kept
          record_fix(FixCodes::RELATIONSHIPS_ASSEMBLED,
                     "Assembled document relationships (preserve-first)",
                     part: "word/_rels/document.xml.rels")
        end

        # Existing rels that survive the assembly, in original order:
        # drops unsupported and package-level types and stale
        # header/footer targets; everything else keeps its rId verbatim
        # (or the allocator's reallocated id when seeding resolved a
        # collision for this target+type).
        def kept_existing_relationships(rels, alloc)
          used_ids = Set.new
          rels.relationships.filter_map do |rel|
            next if unkeepable_rel?(rel)

            rid = allocated_rel_id(rel, alloc, used_ids)
            next if rid && used_ids.include?(rid)

            used_ids << rid if rid
            build_rel(rid, rel.type, rel.target, target_mode: rel.target_mode)
          end
        end

        def unkeepable_rel?(rel)
          unsupported_rel_type?(rel.type) || package_level_rel?(rel.type) ||
            !header_footer_target_present?(rel.target)
        end

        # The allocator's reallocated id when seeding resolved a
        # collision for this target+type; nil otherwise.
        def allocated_rel_id(rel, alloc, used_ids)
          rid = alloc.rid_for(target: rel.target, type: rel.type)
          rid = rel.id if rid.nil? || used_ids.include?(rid)
          rid
        end

        # Register rels for package-carried parts outside the standard
        # defs: OLE/embedded binaries and chart parts. Loaded packages
        # seeded these already (no-op); programmatically added parts
        # get freshly allocated ids from the allocator.
        def register_auxiliary_part_rels(alloc)
          register_embedding_rels(alloc)
          register_chart_rels(alloc)
        end

        def register_embedding_rels(alloc)
          ole = Ooxml::PartRegistry.find_by_key(:ole_object)
          (package.embeddings&.keys || []).each do |target|
            alloc.alloc_rid(target: target, type: ole.rel_type)
          end
        end

        def register_chart_rels(alloc)
          chart = Ooxml::PartRegistry.find_by_key(:chart)
          (package.document&.chart_parts&.values || []).each do |part|
            next unless part.target

            alloc.alloc_rid(target: part.target, type: chart.rel_type)
          end
        end

        # Append rels for present standard parts that have no
        # relationship yet (fresh or newly added parts).
        def append_missing_standard_rels(kept, kept_targets, defs, alloc)
          defs.each do |defn, obj|
            next unless obj
            next if kept_targets.include?(defn.target)

            kept << build_rel(
              alloc.alloc_rid(target: defn.target, type: defn.rel_type),
              defn.rel_type, defn.target
            )
            kept_targets << defn.target
          end
        end

        # Append allocator-registered rels not already present —
        # builder-added images, hyperlinks, charts, headers/footers.
        def append_allocator_rels(kept, kept_targets, alloc)
          alloc.all_rels(scope: :document).each do |entry|
            next unless appendable_allocator_rel?(entry, kept_targets)

            kept << build_rel(
              entry[:id], entry[:type], entry[:target],
              target_mode: entry[:target_mode]
            )
            kept_targets << entry[:target]
          end
        end

        def appendable_allocator_rel?(entry, kept_targets)
          return false if kept_targets.include?(entry[:target])
          return false if unsupported_rel_type?(entry[:type])
          return false if package_level_rel?(entry[:type])

          header_footer_target_present?(entry[:target])
        end

        def unsupported_rel_type?(type)
          UNSUPPORTED_REL_TYPES.include?(type.to_s)
        end

        def package_level_rel?(type)
          PACKAGE_LEVEL_REL_TYPES.include?(type.to_s)
        end

        # Check if a header/footer rel target corresponds to a part the
        # package will emit. All header/footer parts live in the unified
        # store (document.header_footer_parts), whether loaded from the
        # source package or added programmatically; a rel whose target
        # is not in the store points at a part that will not be
        # serialized and must be treated as stale.
        def header_footer_target_present?(target)
          header_like = target.start_with?("header", "footer")
          if header_like && target.end_with?(".xml")
            parts = package.document&.header_footer_parts
            return false unless parts

            return parts.targets.include?(target)
          end
          true
        end

        # [registry key, package part] pairs in content-types emission
        # order; overrides are derived from Ooxml::PartRegistry.
        def content_type_overrides_for_present_parts
          present_part_checks.filter_map do |key, obj|
            next unless obj

            defn = Ooxml::PartRegistry.find_by_key(key)
            Uniword::ContentTypes::Override.new(
              part_name: defn.part_name,
              content_type: defn.content_type,
            )
          end
        end

        def present_part_checks
          core_present_part_checks + aux_present_part_checks
        end

        # Document body and property parts, in emission order.
        def core_present_part_checks
          [
            [:document, package.document],
            [:styles, package.styles],
            [:settings, package.settings],
            [:font_table, package.font_table],
            [:web_settings, package.web_settings],
            [:theme, package.theme],
          ]
        end

        def aux_present_part_checks
          [
            [:core_properties, package.core_properties],
            [:app_properties, package.app_properties],
            [:footnotes, package.footnotes],
            [:endnotes, package.endnotes],
            [:comments, package.comments],
            [:numbering, package.numbering],
          ]
        end
      end
    end
  end
end
