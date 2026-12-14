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
          return ensure_default_section_properties(body) unless body.section_properties

          fill_missing_section_properties(body.section_properties)
        end

        def reconcile_headers_footers
          mark_fresh_header_footer_parts_ignorable
          backfill_legacy_header_footer_parts
          wire_header_footer_parts
        end

        def reconcile_document_body
          return unless profile
          return unless package.document&.body

          doc = package.document
          set_mc_ignorable(doc, prefixes: FULL_IGNORABLE)
          record_fix(FixCodes::MC_IGNORABLE, "Added mc:Ignorable to document body",
                     part: "word/document.xml")

          backfill_document_paragraphs(doc.body)
        end

        private

        # -- section properties --

        def ensure_default_section_properties(body)
          body.section_properties = default_section_properties
          record_fix(FixCodes::SECTION_PROPERTIES_DEFAULTED,
                     "Added default section properties with US Letter page size",
                     part: "word/document.xml")
        end

        def default_section_properties
          Wordprocessingml::SectionProperties.new(
            page_size: Wordprocessingml::PageDefaults.default_page_size,
            page_margins: Wordprocessingml::PageDefaults.default_page_margins,
            columns: Wordprocessingml::PageDefaults.default_columns,
            doc_grid: Wordprocessingml::PageDefaults.default_doc_grid,
          )
        end

        # Fills pgSz/pgMar/cols an existing sectPr arrived without.
        def fill_missing_section_properties(sect_pr)
          filled = [fill_page_size(sect_pr), fill_page_margins(sect_pr),
                    fill_columns(sect_pr)]

          return unless filled.any?

          record_fix(FixCodes::SECTION_PROPERTIES_DEFAULTED,
                     "Filled missing pgSz/pgMar/cols in existing section properties",
                     part: "word/document.xml")
        end

        # Each filler returns the default it applied, or nil when the
        # section already carried the element.
        def fill_page_size(sect_pr)
          return if sect_pr.page_size

          sect_pr.page_size = Wordprocessingml::PageDefaults.default_page_size
        end

        def fill_page_margins(sect_pr)
          return if sect_pr.page_margins

          sect_pr.page_margins = Wordprocessingml::PageDefaults.default_page_margins
        end

        def fill_columns(sect_pr)
          return if sect_pr.columns

          sect_pr.columns = Wordprocessingml::PageDefaults.default_columns
        end

        # -- headers and footers --

        # Fresh (builder-added) parts all share one mc:Ignorable value.
        def mark_fresh_header_footer_parts_ignorable
          parts = package.document&.header_footer_parts
          ignorable = Ooxml::Types::McIgnorable.new(FULL_IGNORABLE)

          parts&.each do |part|
            next unless part.content
            next if part.loaded?

            part.content.mc_ignorable = ignorable
          end
        end

        def backfill_legacy_header_footer_parts
          return if builder_managed?

          backfill_header_footer_paragraphs(package.document&.header_footer_parts,
                                            generate_rsid)
        end

        # Assign rsid/paraId defaults to header/footer paragraphs
        # (legacy, non-builder-managed path only). Seeds preserve the
        # historic per-kind ("hdr:N"/"ftr:N") and per-store ("hfp:N")
        # schemes so generated IDs stay stable across the unified store.
        def backfill_header_footer_paragraphs(parts, rsid)
          return unless parts

          fresh_counts = Hash.new(0)
          parts.each_with_index do |part, pidx|
            next unless part.content

            seed = backfill_seed(part, pidx, fresh_counts)
            backfill_paragraphs(part.content.paragraphs, rsid, seed)
            ensure_w14_ignorable(part.content)
          end
        end

        # Loaded parts keep the per-store "hfp:N" seed; fresh parts
        # count per kind ("hdr:N"/"ftr:N").
        def backfill_seed(part, pidx, fresh_counts)
          return "hfp:#{pidx}" if part.loaded?

          abbrev = part.kind == :footer ? "ftr" : "hdr"
          idx = fresh_counts[part.kind]
          fresh_counts[part.kind] += 1
          "#{abbrev}:#{idx}"
        end

        # Wire builder-added (fresh) header/footer parts into
        # document_rels and sectPr during reconciliation — the single
        # wiring implementation. Loaded parts keep the relationships
        # and section references they arrived with. rIds come from the
        # allocator, the single rId authority.
        def wire_header_footer_parts
          parts = wireable_header_footer_parts
          return unless parts

          doc = package.document
          references = section_references_by_id(doc.body)
          parts.each do |part|
            wire_header_footer_part(doc, part, references)
          end
        end

        # The fresh-or-loaded part store, or nil when the package
        # cannot take header/footer wiring.
        def wireable_header_footer_parts
          doc = package.document
          return unless doc&.body && package.document_rels

          parts = doc.header_footer_parts
          parts unless parts.nil? || parts.empty?
        end

        def wire_header_footer_part(doc, part, references)
          return if part.loaded? || part.target.nil?

          # Looked up by the placeholder rId the builder assigned.
          existing = references[[part.kind, part.r_id]]
          allocate_part_r_id(part)

          if existing
            repoint_section_references(existing, part.r_id)
          elsif part.type
            wire_sect_pr_reference(doc, part.kind, part.type, part.r_id)
          end
        end

        def allocate_part_r_id(part)
          part.r_id = allocator.alloc_rid(target: part.target, type: part.rel_type)
        end

        def repoint_section_references(existing, r_id)
          existing.each do |section, ref|
            next if ref.r_id == r_id

            ref.r_id = r_id
            section.element_order = nil
          end
        end

        # { [kind, rId] => [[section, reference], ...] } over every
        # section, paragraph-level ones first, then the body-level one.
        def section_references_by_id(body)
          body_sections(body).each_with_object({}) do |section, references|
            add_section_references(references, section, :header,
                                   section.header_references)
            add_section_references(references, section, :footer,
                                   section.footer_references)
          end
        end

        def body_sections(body)
          sections = body.paragraphs.filter_map do |paragraph|
            paragraph.properties&.section_properties
          end
          sections << body.section_properties if body.section_properties
          sections
        end

        def add_section_references(references, section, kind, refs)
          refs.each do |ref|
            next unless ref.r_id

            (references[[kind, ref.r_id]] ||= []) << [section, ref]
          end
        end

        def wire_sect_pr_reference(doc, kind, type, r_id)
          sect_pr = doc.body.section_properties
          return unless sect_pr

          refs = section_reference_list(sect_pr, kind)
          return unless refs

          return unless upsert_section_reference(refs, kind, type, r_id)

          sect_pr.element_order = nil
        end

        # Returns the reference that was created or repointed, or nil
        # when the list already carried this rId.
        def upsert_section_reference(refs, kind, type, r_id)
          existing = refs.find { |r| r.type == type }
          return repoint_section_reference(existing, r_id) if existing

          refs << section_reference_class(kind).new(type: type, r_id: r_id)
        end

        def repoint_section_reference(existing, r_id)
          return if existing.r_id == r_id

          existing.r_id = r_id
        end

        def section_reference_list(sect_pr, kind)
          case kind
          when :header then sect_pr.header_references
          when :footer then sect_pr.footer_references
          end
        end

        def section_reference_class(kind)
          kind == :header ? Wordprocessingml::HeaderReference : Wordprocessingml::FooterReference
        end

        # -- document body --

        def backfill_document_paragraphs(body)
          rsid = generate_rsid
          managed = builder_managed?

          body.paragraphs.each_with_index do |para, idx|
            strip_empty_runs(para)
            assign_paragraph_ids(para, rsid, idx) unless managed
          end

          record_paragraph_backfill(managed)
          body.section_properties&.rsid_r ||= rsid
        end

        def assign_paragraph_ids(para, rsid, idx)
          para.rsid_r ||= rsid
          para.rsid_r_default ||= "00000000"
          para.para_id ||= generate_hex_id(idx)
          para.text_id ||= "77777777"
        end

        def record_paragraph_backfill(managed)
          return if managed

          record_fix(FixCodes::PARAGRAPH_BACKFILL,
                     "Assigned rsid and paraId to paragraphs",
                     part: "word/document.xml")
        end
      end
    end
  end
end
