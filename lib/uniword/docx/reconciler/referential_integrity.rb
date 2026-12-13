# frozen_string_literal: true

module Uniword
  module Docx
    class Reconciler
      # Cross-part referential integrity enforcement.
      #
      # Verifies and repairs references between document.xml and other
      # package parts. Both the allocator (builder) path and the legacy
      # (template-loaded) path repair by stripping: identical input yields
      # identical referential outcome regardless of path. Unrepairable
      # leftovers are rejected by the write-time PackageIntegrityChecker.
      # - For removable inline refs (notes, hyperlinks, drawings): strip
      # - For structural refs (styles, numbering): strip
      # - For relationship refs (rId): reconcile against actual parts
      # - For relationship targets: strip rels whose target part the
      #   package does not carry (the part is never re-emitted, so the
      #   rel would dangle in the saved package)
      # - For uniqueness constraints: deduplicate with deterministic resolution
      module ReferentialIntegrity
        def reconcile_referential_integrity
          return unless package.document&.body

          reconcile_reference_repairs
          reconcile_unique_ids_and_targets
          reconcile_style_and_numbering
        end

        private

        # -- Reference repairs (body → other parts) --

        def reconcile_reference_repairs
          reconcile_note_body_references(:footnote)
          reconcile_note_body_references(:endnote)
          reconcile_sect_pr_references
          reconcile_image_references
          reconcile_hyperlink_references
        end

        # -- Note references (body → footnotes.xml / endnotes.xml) --

        def reconcile_note_body_references(type)
          notes = notes_collection_for(type)
          return unless notes

          defined_ids = note_defined_ids(notes, type)
          removed = strip_dangling_note_references(package.document.body, type, defined_ids)

          record_removal_fix(FixCodes::DANGLING_NOTE_REFERENCE_REMOVED, removed,
                             "Removed %d dangling #{type}note reference(s) in body",
                             "word/document.xml")
        end

        def note_defined_ids(notes, type)
          note_entries_for(notes, type)
            .reject { |e| VALID_NOTE_TYPES.include?(e.type) }
            .filter_map(&:id).to_set
        end

        def strip_dangling_note_references(body, type, defined_ids)
          removed = 0

          walk_body_paragraphs(body) do |para|
            para.runs.reject! do |run|
              ref = note_reference_from_run(run, type)
              next false unless ref&.id
              next false if defined_ids.include?(ref.id)

              removed += 1
            end
          end

          removed
        end

        # -- Section property references (sectPr → document.xml.rels) --

        # Strip header/footer references whose rId does not resolve.
        # Builder-registered headers/footers are wired into document_rels
        # during Group 1 (wire_header_footer_parts), so any reference
        # still dangling here has no backing part in the unified store.
        def reconcile_sect_pr_references
          sect_pr = package.document&.body&.section_properties
          return unless sect_pr

          removed = strip_dangling_sect_refs(sect_pr)

          record_removal_fix(FixCodes::DANGLING_HEADER_FOOTER_REMOVED, removed,
                             "Removed %d dangling header/footer reference(s) from sectPr",
                             "word/document.xml")
        end

        def strip_dangling_sect_refs(sect_pr)
          valid_rids = collect_valid_header_footer_rids
          removed = 0

          [sect_pr.header_references, sect_pr.footer_references].each do |refs|
            next unless refs

            removed += prune_invalid_sect_refs(refs, valid_rids)
          end

          removed
        end

        def prune_invalid_sect_refs(refs, valid_rids)
          removed = refs.count { |r| r.r_id && !valid_rids.include?(r.r_id) }
          refs.reject! { |r| r.r_id && !valid_rids.include?(r.r_id) }

          removed
        end

        def collect_valid_header_footer_rids
          rids = Set.new

          (package.document&.header_footer_parts || []).each do |part|
            rids << part.r_id if part.r_id
          end

          collect_rels_by_type(rids,
                               "officeDocument/2006/relationships/header",
                               "officeDocument/2006/relationships/footer")

          rids
        end

        def reconcile_style_and_numbering
          reconcile_style_references
          reconcile_style_inheritance
          reconcile_numbering_body_references
        end

        # -- Style references (body → styles.xml) --

        def reconcile_style_references
          styles = package.styles
          return unless styles

          defined_ids = styles.styles.to_set(&:id)
          style_names = styles.styles.to_set { |s| s.name&.val }.compact

          removed = strip_dangling_style_references(package.document.body, defined_ids, style_names)

          record_removal_fix(FixCodes::DANGLING_STYLE_REFERENCE_REMOVED, removed,
                             "Removed %d dangling style reference(s) from body",
                             "word/document.xml")
        end

        def strip_dangling_style_references(body, defined_ids, style_names)
          removed = 0

          walk_body_paragraphs(body) do |para|
            removed += reconcile_paragraph_style(para, defined_ids, style_names)
            removed += reconcile_run_styles(para, defined_ids, style_names)
          end

          walk_body_tables(body) do |table|
            removed += strip_dangling_table_style(table, defined_ids, style_names)
          end

          removed
        end

        def strip_dangling_table_style(table, defined_ids, style_names)
          return 0 unless table_style_dangling?(table.properties&.style,
                                                defined_ids, style_names)

          table.properties.style = nil
          1
        end

        # -- Style inheritance (styles.xml self-references) --

        def reconcile_style_inheritance
          styles = package.styles
          return unless styles

          defined_ids = styles.styles.to_set(&:id)
          stripped = styles.styles.sum { |style| strip_dangling_style_links(style, defined_ids) }

          record_removal_fix(FixCodes::DANGLING_BASED_ON_REMOVED, stripped,
                             "Removed %d dangling basedOn/link reference(s) in styles",
                             "word/styles.xml")
        end

        def strip_dangling_style_links(style, defined_ids)
          strip_dangling_based_on(style, defined_ids) +
            strip_dangling_style_link(style, defined_ids)
        end

        def strip_dangling_based_on(style, defined_ids)
          based_on = style.basedOn
          return 0 unless based_on&.val && !defined_ids.include?(based_on.val)

          style.basedOn = nil
          1
        end

        def strip_dangling_style_link(style, defined_ids)
          link = style.link
          return 0 unless link&.val && !defined_ids.include?(link.val)

          style.link = nil
          1
        end

        # -- Numbering references (body → numbering.xml) --

        def reconcile_numbering_body_references
          numbering = package.numbering
          return unless numbering

          defined_num_ids = numbering.instances.to_set(&:num_id)
          return if defined_num_ids.empty?

          removed = strip_dangling_numbering_references(package.document.body, defined_num_ids)

          record_removal_fix(FixCodes::DANGLING_NUMBERING_REMOVED, removed,
                             "Removed %d dangling numbering reference(s) from body",
                             "word/document.xml")
        end

        def strip_dangling_numbering_references(body, defined_num_ids)
          removed = 0

          walk_body_paragraphs(body) do |para|
            num_pr = para.properties&.numbering_properties
            next unless num_pr && dangling_paragraph_numbering?(num_pr, defined_num_ids)

            para.properties.numbering_properties = nil
            removed += 1
          end

          removed
        end

        def dangling_paragraph_numbering?(num_pr, defined_num_ids)
          num_id = numbering_num_id_value(num_pr)
          return false unless num_id
          return false if num_id.zero?
          return false if defined_num_ids.include?(num_id)

          true
        end

        # -- Image references (blip/@r:embed → document.xml.rels) --

        # Remove drawings whose r:embed has no backing image: either no
        # matching relationship, or a relationship whose target part the
        # package does not carry (the rel is R32-stripped below, so both
        # repairs complete in a single pass regardless of order).
        def reconcile_image_references
          rels = package.document_rels
          return unless rels

          valid_rids = rels.relationships.to_set(&:id)
          return if valid_rids.empty?

          removed = strip_dangling_image_references(package.document.body, rels)

          record_removal_fix(FixCodes::DANGLING_DRAWING_REMOVED, removed,
                             "Removed %d drawing(s) with dangling image reference(s)",
                             "word/document.xml")
        end

        def strip_dangling_image_references(body, rels)
          valid_rids = rels.relationships.to_set(&:id)
          targets_by_id = rels.relationships.to_h { |r| [r.id, r.target] }

          strip_run_drawings(body, valid_rids, targets_by_id, carried_part_paths)
        end

        def strip_run_drawings(body, valid_rids, targets_by_id, carried)
          removed = 0

          walk_body_paragraphs(body) do |para|
            (para.runs || []).each do |run|
              removed += strip_dangling_run_drawings(run, valid_rids, targets_by_id, carried)
            end
          end

          removed
        end

        def strip_dangling_run_drawings(run, valid_rids, targets_by_id, carried)
          return 0 unless run.drawings

          kept = run.drawings.reject do |drawing|
            dangling_drawing?(drawing, valid_rids, targets_by_id, carried)
          end
          removed = run.drawings.size - kept.size

          run.drawings = kept
          removed
        end

        # A drawing is dangling when it carries embed references and
        # none of them resolves to a relationship with a carried target.
        def dangling_drawing?(drawing, valid_rids, targets_by_id, carried)
          rids = drawing_embed_rids(drawing)
          return false if rids.empty?

          rids.none? do |rid|
            valid_rids.include?(rid) &&
              carried_relationship_target?(targets_by_id[rid], carried)
          end
        end

        # A rel target backs the rId only when the package emits it
        # (External and fragment targets do not need a part).
        def carried_relationship_target?(target, carried)
          target = target.to_s
          return true if target.empty? || target.start_with?("#")

          carried.include?(resolve_relationship_target("word", target))
        end

        # -- Hyperlink references (hyperlink/@r:id → document.xml.rels) --

        # Repair hyperlink references: dangling rIds are stripped (like
        # other referential repairs); literal URLs placed in r:id by
        # Builder.hyperlink's target= are promoted to proper External
        # relationships so the package stays valid and the link survives.
        def reconcile_hyperlink_references
          rels = package.document_rels
          return unless rels

          valid_rids = rels.relationships.to_set(&:id)
          return if valid_rids.empty?

          removed, promoted = strip_or_promote_hyperlinks(package.document.body, rels, valid_rids)

          record_hyperlink_fixes(removed, promoted)
        end

        # Promoted links are recorded first, mirroring the original order.
        def record_hyperlink_fixes(removed, promoted)
          record_removal_fix(FixCodes::HYPERLINK_RELATIONSHIP_CREATED, promoted,
                             "Promoted %d literal hyperlink target(s) " \
                             "to external relationship(s)",
                             "word/_rels/document.xml.rels")
          record_removal_fix(FixCodes::DANGLING_HYPERLINK_REMOVED, removed,
                             "Removed %d dangling hyperlink reference(s) from body",
                             "word/document.xml")
        end

        def strip_or_promote_hyperlinks(body, rels, valid_rids)
          removed = 0
          promoted = 0

          walk_body_paragraphs(body) do |para|
            para_removed, para_promoted = strip_or_promote_para_hyperlinks(para, rels, valid_rids)
            removed += para_removed
            promoted += para_promoted
          end

          [removed, promoted]
        end

        def strip_or_promote_para_hyperlinks(para, rels, valid_rids)
          hyperlinks = para.hyperlinks || []
          links_before = hyperlinks.size
          rels_before = rels.relationships.size

          hyperlinks.delete_if do |hl|
            disposition = hyperlink_disposition(hl, rels, valid_rids)

            disposition == :dangling
          end

          [links_before - hyperlinks.size, rels_before - rels.relationships.size]
        end

        # :kept (anchor or known rId), :dangling (rId-shaped id with no
        # backing relationship), or :promoted (literal URL in r:id →
        # promoted to an External relationship).
        def hyperlink_disposition(hyperlink, rels, valid_rids)
          return :kept if keepable_hyperlink?(hyperlink, valid_rids)

          if hyperlink.id.match?(/\ArId\d+\z/i)
            :dangling
          else
            promote_literal_hyperlink(rels, hyperlink, valid_rids)
            :promoted
          end
        end

        def keepable_hyperlink?(hyperlink, valid_rids)
          hyperlink.anchor || !hyperlink.id || valid_rids.include?(hyperlink.id)
        end

        # Promote a hyperlink whose r:id holds a literal URL to a proper
        # External relationship, repointing the hyperlink at the new rId.
        # The rId comes from the allocator (single authority); repeated
        # literals for the same URL share one relationship.
        def promote_literal_hyperlink(rels, hyperlink, valid_rids)
          url = hyperlink.id.to_s
          rel_type = Ooxml::PartRegistry.find_by_key(:hyperlink).rel_type
          new_rid = allocator.alloc_rid(target: url, type: rel_type,
                                        target_mode: "External")
          ensure_external_relationship(rels, url, rel_type, new_rid, valid_rids)
          hyperlink.id = new_rid
        end

        def ensure_external_relationship(rels, url, rel_type, new_rid, valid_rids)
          return if valid_rids.include?(new_rid)

          rels.relationships << Ooxml::Relationships::PackageRelationship.new(
            id: new_rid, type: rel_type, target: url, target_mode: "External",
          )
          valid_rids << new_rid
        end

        # -- Uniqueness constraints --

        def reconcile_unique_ids_and_targets
          ensure_para_id_uniqueness
          ensure_rid_uniqueness
          reconcile_relationship_targets
        end

        def ensure_para_id_uniqueness
          collisions = resolve_para_id_collisions({})

          return unless collisions.positive?

          record_fix(FixCodes::PARAGRAPH_BACKFILL,
                     "Resolved #{collisions} paraId collision(s)",
                     part: "word/document.xml")
        end

        def resolve_para_id_collisions(seen)
          collisions = 0

          walk_all_paragraphs do |para|
            collisions += 1 if para_id_collision?(para, seen, collisions)
          end

          collisions
        end

        # True for a repeat paraId (which gets renamed); first
        # occurrences are remembered.
        def para_id_collision?(para, seen, collision_number)
          pid = para.para_id
          return false unless pid

          first_occurrence = !seen.key?(pid)
          seen[pid] = true
          return false if first_occurrence

          para.para_id = generate_hex_id("collision:#{collision_number}")
          true
        end

        # rId uniqueness safety net. With the allocator as single
        # authority, duplicate rIds are impossible by construction; this
        # pass only fires on pathological source input (duplicate ids
        # in the loaded rels). Duplicates are renamed — never
        # renumbered wholesale — with fresh ids from the allocator.
        def ensure_rid_uniqueness
          rels = package.document_rels
          return unless rels

          duplicates = find_duplicate_rids(rels)
          return if duplicates.empty?

          rename_duplicate_rids(duplicates)

          record_fix(FixCodes::RELATIONSHIPS_ASSEMBLED,
                     "Resolved #{duplicates.size} rId collision(s)",
                     part: "word/_rels/document.xml.rels")
        end

        # Keeps the FIRST occurrence of each id; later occurrences are
        # the duplicates.
        def find_duplicate_rids(rels)
          seen = {}
          rels.relationships.select do |rel|
            next false unless rel.id

            duplicate = seen.key?(rel.id)
            seen[rel.id] = true
            duplicate
          end
        end

        # Rename duplicate rels with fresh allocator ids and register
        # the new bindings so later lookups stay consistent.
        def rename_duplicate_rids(duplicates)
          duplicates.each { |rel| rename_duplicate_rid(rel) }
        end

        def rename_duplicate_rid(rel)
          old_id = rel.id
          rel.id = allocator.register_rid(
            allocator.next_free_rid,
            target: rel.target, type: rel.type,
            target_mode: rel.target_mode
          )
          record_fix(FixCodes::RELATIONSHIPS_ASSEMBLED,
                     "Deduplicated rId #{old_id} → #{rel.id}",
                     part: "word/_rels/document.xml.rels")
        end

        # -- Relationship targets (rels → emitted parts) --

        # Strip relationships whose target part the package does not
        # carry. Group 3 preserves non-standard source rels verbatim,
        # including rels to parts uniword does not model (e.g.
        # docProps/meta.xml); those parts are never re-emitted, so the
        # rel would dangle (OPC-006) in the saved package.
        def reconcile_relationship_targets
          carried = carried_part_paths

          rels_collections.each do |rels, base_dir, part|
            strip_dangling_relationship_targets(rels, base_dir, carried,
                                                part)
          end
        end

        # [rels, base directory, .rels part path] for every relationships
        # part the package serializes.
        def rels_collections
          [
            [package.package_rels, "", "_rels/.rels"],
            [package.document_rels, "word", "word/_rels/document.xml.rels"],
            [package.settings_rels, "word", "word/_rels/settings.xml.rels"],
            [package.theme_rels, "word/theme",
             "word/theme/_rels/theme1.xml.rels"],
            [package.footnotes_rels, "word", "word/_rels/footnotes.xml.rels"],
            [package.endnotes_rels, "word", "word/_rels/endnotes.xml.rels"],
          ]
        end

        def strip_dangling_relationship_targets(rels, base_dir, carried,
                                                part)
          return unless rels&.relationships

          dangling = rels.relationships.select do |rel|
            dangling_relationship_target?(rel, base_dir, carried)
          end
          return if dangling.empty?

          dangling.each { |rel| rels.relationships.delete(rel) }
          record_target_removal(dangling, part)
        end

        def record_target_removal(dangling, part)
          targets = dangling.map { |rel| rel.target.to_s }.join(", ")
          record_fix(FixCodes::DANGLING_RELATIONSHIP_TARGET_REMOVED,
                     "Removed #{dangling.size} relationship(s) to parts " \
                     "not carried by the package: #{targets}",
                     part: part)
        end

        # A relationship dangles when it is internal and its resolved
        # target is not among the parts the save path emits.
        def dangling_relationship_target?(rel, base_dir, carried)
          return false if rel.target_mode.to_s == "External"

          target = rel.target.to_s
          return false if target.empty? || target.start_with?("#")

          !carried.include?(resolve_relationship_target(base_dir, target))
        end

        # Resolve a relationship target to a normalized package path,
        # handling package-absolute (leading slash) targets and "..".
        def resolve_relationship_target(base_dir, target)
          return target[1..] if target.start_with?("/")

          normalize_package_path(File.join(base_dir, target))
        end

        # Lexically normalize a package-relative path (resolve "." and
        # ".." segments). Deliberately avoids File.expand_path, which
        # prepends a drive letter on Windows.
        def normalize_package_path(path)
          segments = []
          path.split("/").each do |segment|
            next if segment.empty? || segment == "."

            segment == ".." ? segments.pop : segments << segment
          end
          segments.join("/")
        end

        # Package paths the save path emits — answered by the
        # PartRegistry (single authority), derived from model presence
        # and part collections.
        def carried_part_paths
          Ooxml::PartRegistry.emitted_paths(package)
        end

        # -- Traversal helpers --

        def record_removal_fix(fix_code, count, message, part)
          return unless count.positive?

          record_fix(fix_code, message % count, part: part)
        end

        def reconcile_paragraph_style(para, defined_ids, style_names)
          style_ref = Array(para.properties&.style).first
          return 0 unless style_ref_dangling?(style_ref, defined_ids, style_names)

          para.properties.style = nil
          1
        end

        def reconcile_run_styles(para, defined_ids, style_names)
          removed = 0
          (para.runs || []).each do |run|
            next unless style_ref_dangling?(run.properties&.style, defined_ids, style_names)

            run.properties.style = nil
            removed += 1
          end
          removed
        end

        # Paragraph and run style references use the rStyle/pStyle value
        # attribute; table style references use w:val.
        def style_ref_dangling?(style_ref, defined_ids, style_names)
          return false unless style_ref&.value
          return false if defined_ids.include?(style_ref.value)
          return false if style_names.include?(style_ref.value)

          true
        end

        def table_style_dangling?(style_ref, defined_ids, style_names)
          return false unless style_ref&.val
          return false if defined_ids.include?(style_ref.val)
          return false if style_names.include?(style_ref.val)

          true
        end

        # Extract rIds from the blip chains: drawing → inline/anchor →
        # graphic → graphicData → picture → blipFill → blip → embed
        def drawing_embed_rids(drawing)
          [drawing.inline, drawing.anchor].compact.filter_map do |container|
            drawing_embed_rid(container)
          end
        end

        def drawing_embed_rid(container)
          blip = drawing_blip(container)
          return unless blip&.embed

          blip.embed.to_s
        end

        def drawing_blip(container)
          container.graphic&.graphic_data&.picture&.blip_fill&.blip
        end

        def numbering_num_id_value(num_pr)
          val = num_pr.num_id
          return nil unless val

          val.is_a?(Integer) ? val : val.value
        end

        def collect_rels_by_type(rids, *type_fragments)
          return unless package.document_rels

          package.document_rels.relationships.each do |rel|
            t = rel.type.to_s
            rids << rel.id if type_fragments.any? { |frag| t.include?(frag) }
          end
        end
      end
    end
  end
end
