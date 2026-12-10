# frozen_string_literal: true

module Uniword
  module Docx
    class Reconciler
      # Document body reconciliation.
      #
      # Handles section properties, headers/footers, and their
      # mc:Ignorable and paragraph backfill.
      module Body
        def reconcile_section_properties
          return unless package.document&.body

          body = package.document.body

          unless body.section_properties
            body.section_properties = Wordprocessingml::SectionProperties.new(
              page_size: Wordprocessingml::PageDefaults.default_page_size,
              page_margins: Wordprocessingml::PageDefaults.default_page_margins,
              columns: Wordprocessingml::PageDefaults.default_columns,
              doc_grid: Wordprocessingml::PageDefaults.default_doc_grid,
            )
            record_fix(FixCodes::SECTION_PROPERTIES_DEFAULTED,
                       "Added default section properties with US Letter page size",
                       part: "word/document.xml")
            return
          end

          sect_pr = body.section_properties
          fixed = false
          unless sect_pr.page_size
            sect_pr.page_size = Wordprocessingml::PageDefaults.default_page_size
            fixed = true
          end
          unless sect_pr.page_margins
            sect_pr.page_margins = Wordprocessingml::PageDefaults.default_page_margins
            fixed = true
          end
          unless sect_pr.columns
            sect_pr.columns = Wordprocessingml::PageDefaults.default_columns
            fixed = true
          end
          if fixed
            record_fix(FixCodes::SECTION_PROPERTIES_DEFAULTED,
                       "Filled missing pgSz/pgMar/cols in existing section properties",
                       part: "word/document.xml")
          end
        end

        def reconcile_headers_footers
          parts = package.document&.header_footer_parts
          ignorable = Ooxml::Types::McIgnorable.new(FULL_IGNORABLE)

          parts&.each do |part|
            next unless part.content
            next if part.loaded?

            part.content.mc_ignorable = ignorable
          end

          unless builder_managed?
            backfill_header_footer_paragraphs(parts, generate_rsid)
          end

          wire_header_footer_parts
        end

        private

        # Assign rsid/paraId defaults to header/footer paragraphs
        # (legacy, non-builder-managed path only). Seeds preserve the
        # historic per-kind ("hdr:N"/"ftr:N") and per-store ("hfp:N")
        # schemes so generated IDs stay stable across the unified store.
        def backfill_header_footer_paragraphs(parts, rsid)
          return unless parts

          fresh_counts = Hash.new(0)
          parts.each_with_index do |part, pidx|
            next unless part.content

            if part.loaded?
              backfill_paragraphs(part.content.paragraphs, rsid, "hfp:#{pidx}")
            else
              abbrev = part.kind == :footer ? "ftr" : "hdr"
              idx = fresh_counts[part.kind]
              fresh_counts[part.kind] += 1
              backfill_paragraphs(part.content.paragraphs, rsid,
                                  "#{abbrev}:#{idx}")
            end
            ensure_w14_ignorable(part.content)
          end
        end

        # Wire builder-added (fresh) header/footer parts into
        # document_rels and sectPr during reconciliation — the single
        # wiring implementation. Loaded parts keep the relationships
        # and section references they arrived with. rIds come from the
        # allocator, the single rId authority.
        def wire_header_footer_parts
          doc = package.document
          return unless doc&.body

          parts = doc.header_footer_parts
          return if parts.nil? || parts.empty?

          return unless package.document_rels

          references = section_references_by_id(doc.body)
          parts.each do |part|
            next if part.loaded? || part.target.nil?

            existing = references[[part.kind, part.r_id]]
            r_id = allocator.alloc_rid(target: part.target,
                                       type: part.rel_type)
            part.r_id = r_id
            if existing
              existing.each do |section, ref|
                next if ref.r_id == r_id

                ref.r_id = r_id
                section.element_order = nil
              end
            elsif part.type
              wire_sect_pr_reference(doc, part.kind, part.type, r_id)
            end
          end
        end

        def section_references_by_id(body)
          sections = body.paragraphs.filter_map do |paragraph|
            paragraph.properties&.section_properties
          end
          sections << body.section_properties if body.section_properties
          sections.each_with_object({}) do |section, references|
            { header: section.header_references,
              footer: section.footer_references }.each do |kind, refs|
              refs.each do |ref|
                next unless ref.r_id

                (references[[kind, ref.r_id]] ||= []) << [section, ref]
              end
            end
          end
        end

        def wire_sect_pr_reference(doc, kind, type, r_id)
          sect_pr = doc.body.section_properties
          return unless sect_pr

          refs = case kind
                 when :header then sect_pr.header_references
                 when :footer then sect_pr.footer_references
                 end
          return unless refs

          existing = refs.find { |r| r.type == type }
          if existing
            return if existing.r_id == r_id

            existing.r_id = r_id
          else
            ref_class = if kind == :header
                          Wordprocessingml::HeaderReference
                        else
                          Wordprocessingml::FooterReference
                        end
            refs << ref_class.new(type: type, r_id: r_id)
          end
          sect_pr.element_order = nil
        end

        def reconcile_document_body
          return unless profile
          return unless package.document&.body

          doc = package.document
          set_mc_ignorable(doc, prefixes: FULL_IGNORABLE)

          record_fix(FixCodes::MC_IGNORABLE, "Added mc:Ignorable to document body",
                     part: "word/document.xml")

          body = doc.body
          rsid = generate_rsid

          body.paragraphs.each_with_index do |para, idx|
            strip_empty_runs(para)
            next if builder_managed?

            para.rsid_r ||= rsid
            para.rsid_r_default ||= "00000000"
            para.para_id ||= generate_hex_id(idx)
            para.text_id ||= "77777777"
          end

          unless builder_managed?
            record_fix(FixCodes::PARAGRAPH_BACKFILL,
                       "Assigned rsid and paraId to paragraphs",
                       part: "word/document.xml")
          end

          sect_pr = body.section_properties
          return unless sect_pr

          sect_pr.rsid_r ||= rsid
        end
      end
    end
  end
end
