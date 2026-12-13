# frozen_string_literal: true

module Uniword
  module Docx
    class Reconciler
      # Profile-dependent support parts reconciliation.
      #
      # Populates settings, font table, styles, numbering, web settings,
      # and document/app/core properties with profile-appropriate defaults.
      # Only runs when a profile is provided.
      module Parts
        def reconcile_settings
          return unless profile

          new_settings = package.settings.nil?
          settings = package.settings ||= Wordprocessingml::Settings.new

          apply_settings_view_defaults(settings, new_settings)
          apply_settings_content_defaults(settings)
          apply_settings_sequence_anchors(settings)
          generate_settings_doc_ids(settings)

          set_mc_ignorable(settings)
        end

        def reconcile_font_table
          return unless profile

          font_table = ensure_font_table
          set_mc_ignorable(font_table)

          populate_empty_font_table(font_table)
        end

        def reconcile_styles
          return unless profile

          styles = ensure_styles_part
          apply_styles_defaults(styles)
        end

        def reconcile_numbering
          return unless profile
          return unless package.numbering

          set_mc_ignorable(package.numbering, prefixes: FULL_IGNORABLE)

          generate_durable_ids(package.numbering)
          report_missing_abstract_nums(package.numbering)
        end

        def reconcile_web_settings
          return unless profile

          ws = package.web_settings
          ws ||= begin
            package.web_settings = Wordprocessingml::WebSettings.new
            package.web_settings
          end

          set_mc_ignorable(ws)
          record_fix(FixCodes::MC_IGNORABLE, "Cleared mc:Ignorable on webSettings",
                     part: "word/webSettings.xml")
        end

        def reconcile_app_properties
          return unless profile

          app = ensure_app_properties

          apply_app_identity(app)
          apply_app_statistics(app)
          apply_app_flags(app)

          record_fix(FixCodes::APP_PROPERTIES_ENSURED,
                     "Ensured app properties with statistics",
                     part: "docProps/app.xml")
        end

        def reconcile_core_properties
          return unless profile

          rebuild_core_properties

          props = package.core_properties

          apply_core_profile_fields(props)
          apply_core_timestamps(props)

          props.revision = "1" unless props.revision
          record_fix(FixCodes::CORE_PROPERTIES_REBUILT,
                     "Rebuilt core properties with namespace declarations",
                     part: "docProps/core.xml")
        end

        private

        # -- settings.xml --

        # View-related settings that only newly-created settings parts
        # should receive on top of the content defaults.
        def apply_settings_view_defaults(settings, new_settings)
          settings.zoom ||= Wordprocessingml::Zoom.new(percent: 100)

          ensure_page_boundaries_default(settings, new_settings)

          settings.proof_state ||= Wordprocessingml::ProofState.new(
            spelling: "clean", grammar: "clean",
          )
          settings.default_tab_stop ||= Wordprocessingml::DefaultTabStop.new(val: "720")
          settings.character_spacing_control ||=
            Wordprocessingml::CharacterSpacingControl.new(val: "doNotCompress")
        end

        def ensure_page_boundaries_default(settings, new_settings)
          return unless new_settings && settings.do_not_display_page_boundaries.nil?

          settings.do_not_display_page_boundaries =
            Wordprocessingml::DoNotDisplayPageBoundaries.new
          ensure_element_in_order(settings, "doNotDisplayPageBoundaries",
                                  after: "zoom")
        end

        # Content defaults: each left untouched when already set.
        def apply_settings_content_defaults(settings)
          apply_settings_office_defaults(settings)
          apply_settings_language_defaults(settings)
          apply_settings_list_defaults(settings)
        end

        def apply_settings_office_defaults(settings)
          settings.compat ||= build_compat
          settings.rsids ||= build_rsids(generate_rsid)
          settings.math_pr ||= build_math_pr
        end

        def apply_settings_language_defaults(settings)
          settings.theme_font_lang ||= Wordprocessingml::ThemeFontLang.new(
            val: profile.lang, east_asia: profile.east_asia_lang,
          )
          settings.clr_scheme_mapping ||= build_clr_scheme_mapping
        end

        def apply_settings_list_defaults(settings)
          settings.decimal_symbol ||= Wordprocessingml::DecimalSymbol.new(val: profile.decimal_symbol)
          settings.list_separator ||= Wordprocessingml::ListSeparator.new(val: profile.list_separator)
        end

        # CT_Settings sequence: ... compat, docVars, rsids, m:mathPr ...
        # Fixtures carrying rsids last serialize it after the appended
        # siblings and fail strict sequence validation, but anchoring it
        # on compat unconditionally pushed rsids ahead of a parsed
        # w:docVars block (template settings carry one), breaking the
        # sequence the other way. Anchor on docVars when present.
        def apply_settings_sequence_anchors(settings)
          rsids_anchor = settings.doc_vars ? "docVars" : "compat"
          Ooxml::ElementOrder.move_once(settings, "rsids", after: rsids_anchor)

          return unless settings.update_fields

          # w:updateFields set by the user/API: ensure it serializes —
          # parsed settings carry a stored element_order that lacks it.
          ensure_element_in_order(settings, "updateFields",
                                  after: "characterSpacingControl")
        end

        def generate_settings_doc_ids(settings)
          generate_w14_doc_id(settings)
          generate_w15_doc_id(settings)
        end

        def generate_w14_doc_id(settings)
          return if settings.w14_doc_id

          settings.w14_doc_id = Wordprocessingml::W14DocId.new(
            val: hex_derive("w14_doc_id", 4),
          )
          record_fix(FixCodes::DOC_ID_GENERATED, "Generated w14:docId",
                     part: "word/settings.xml")
        end

        def generate_w15_doc_id(settings)
          return if settings.w15_doc_id

          raw = hex_derive("w15_doc_id", 16)
          formatted = "#{raw[0..7]}-#{raw[8..11]}-#{raw[12..15]}-" \
                      "#{raw[16..19]}-#{raw[20..31]}"
          settings.w15_doc_id = Wordprocessingml::W15DocId.new(
            val: "{#{formatted.upcase}}",
          )
          record_fix(FixCodes::DOC_ID_GENERATED,
                     "Generated w15:docId in GUID format",
                     part: "word/settings.xml")
        end

        # -- fontTable.xml --

        def ensure_font_table
          font_table = package.font_table
          font_table ||= begin
            package.font_table = Wordprocessingml::FontTable.new
            record_fix(FixCodes::FONT_TABLE_CREATED, "Created font table",
                       part: "word/fontTable.xml")
            package.font_table
          end
          font_table
        end

        def populate_empty_font_table(font_table)
          return unless font_table.fonts.empty?

          metadata = load_font_metadata
          return unless metadata

          font_names_for_profile.each do |name|
            add_profile_font(font_table, metadata, name)
          end

          set_mc_ignorable(font_table)
          record_fix(FixCodes::FONT_TABLE_CREATED,
                     "Populated font table with profile fonts and signatures",
                     part: "word/fontTable.xml")
        end

        def add_profile_font(font_table, metadata, name)
          meta = metadata[name]
          return unless meta

          font = build_profile_font(name, meta)
          add_font_signature(font, meta["sig"] || {})

          font.alt_name = Wordprocessingml::AltName.new(val: meta["alt_name"]) if meta["alt_name"]

          font_table.fonts << font
        end

        def build_profile_font(name, meta)
          Wordprocessingml::Font.new(
            name: name,
            panose1: Wordprocessingml::Panose1.new(val: meta["panose1"]),
            charset: Wordprocessingml::Charset.new(val: meta["charset"]),
            family: Wordprocessingml::Family.new(val: meta["family"]),
            pitch: Wordprocessingml::Pitch.new(val: meta["pitch"]),
          )
        end

        def add_font_signature(font, sig_data)
          return unless sig_data["usb0"] || sig_data["csb0"]

          font.sig = Wordprocessingml::Sig.new(
            usb0: sig_data["usb0"], usb1: sig_data["usb1"],
            usb2: sig_data["usb2"], usb3: sig_data["usb3"],
            csb0: sig_data["csb0"], csb1: sig_data["csb1"]
          )
        end

        # -- styles.xml --

        def ensure_styles_part
          package.styles ||= Wordprocessingml::StylesConfiguration.new(include_defaults: false)
        end

        def apply_styles_defaults(styles)
          styles.doc_defaults ||= build_doc_defaults
          styles.latent_styles ||= build_latent_styles

          ensure_default_styles(styles)

          set_mc_ignorable(styles)
          record_fix(FixCodes::STYLE_DEFAULTS_ADDED,
                     "Ensured styles have docDefaults, latentStyles, and default styles",
                     part: "word/styles.xml")
        end

        # -- numbering.xml --

        def generate_durable_ids(numbering)
          numbering.instances.each_with_index do |inst, idx|
            next if inst.durable_id

            raw = hex_derive("durableId:#{inst.num_id}:#{idx}", 4).to_i(16)
            raw = raw - 0x100000000 if raw >= 0x80000000
            inst.durable_id = raw.to_s
            record_fix(FixCodes::NUMBERING_REFERENCED,
                       "Generated w16cid:durableId for numId=#{inst.num_id}",
                       part: "word/numbering.xml")
          end
        end

        def report_missing_abstract_nums(numbering)
          numbering.instances.each do |inst|
            next unless inst.abstract_num_id

            abs_id = abstract_num_id_value(inst)
            defn = package.numbering.definitions.find { |d| d.abstract_num_id == abs_id }
            next if defn

            record_fix(FixCodes::NUMBERING_REFERENCED,
                       "Numbering instance numId=#{inst.num_id} references " \
                       "missing abstractNumId=#{abs_id}",
                       part: "word/numbering.xml")
          end
        end

        def abstract_num_id_value(inst)
          value = inst.abstract_num_id
          value.is_a?(Uniword::Wordprocessingml::AbstractNumId) ? value.val : value
        end

        # -- docProps/app.xml --

        def ensure_app_properties
          package.app_properties ||= Ooxml::AppProperties.new
        end

        def apply_app_identity(app)
          app.template = "Normal.dotm"
          app.application = profile.application_name
          app.app_version = profile.app_version
          apply_app_company(app)
        end

        def apply_app_company(app)
          return unless profile.user_company && !profile.user_company.empty?

          app.company = profile.user_company
        end

        def apply_app_statistics(app)
          return if app.pages && !app.pages.to_s.empty?

          stats = calculate_document_statistics
          apply_document_counts(app, stats)
          apply_document_character_counts(app, stats)
        end

        def apply_document_counts(app, stats)
          app.pages = stats[:pages].to_s
          app.words = stats[:words].to_s
          app.paragraphs = stats[:paragraphs].to_s
          app.lines = stats[:lines].to_s
        end

        def apply_document_character_counts(app, stats)
          app.characters = stats[:characters].to_s
          app.characters_with_spaces = stats[:characters_with_spaces].to_s
        end

        def apply_app_flags(app)
          apply_app_document_flags(app)
          apply_app_link_flags(app)

          app.heading_pairs = nil
          app.titles_of_parts = nil
        end

        # Document-wide flags Word expects to be present.
        def apply_app_document_flags(app)
          app.total_time = app.total_time || "0"
          app.scale_crop = app.scale_crop || "false"
          app.doc_security = app.doc_security || "0"
        end

        # Link and shared-document state flags.
        def apply_app_link_flags(app)
          app.links_up_to_date = app.links_up_to_date || "false"
          app.shared_doc = app.shared_doc || "false"
          app.hyperlinks_changed = app.hyperlinks_changed || "false"
        end

        # -- docProps/core.xml --

        def rebuild_core_properties
          old_cp = package.core_properties
          package.core_properties = Ooxml::CoreProperties.new(
            **core_properties_fields(old_cp),
          )
        end

        # Only document text fields survive the rebuild; identity and
        # timestamps are reapplied by the caller.
        def core_properties_fields(old_cp)
          return {} unless old_cp

          {
            title: old_cp.title, subject: old_cp.subject,
            creator: old_cp.creator, keywords: old_cp.keywords,
            description: old_cp.description,
            last_modified_by: old_cp.last_modified_by, revision: old_cp.revision,
            created: old_cp.created, modified: old_cp.modified
          }
        end

        def apply_core_profile_fields(props)
          apply_core_author(props)

          props.last_modified_by ||= profile.application_name
        end

        def apply_core_author(props)
          return unless profile.user_name && !profile.user_name.empty?

          props.last_modified_by = profile.user_name
          props.creator ||= profile.user_name
        end

        def apply_core_timestamps(props)
          now = Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
          props.modified = Ooxml::Types::DctermsModifiedType.new(
            value: now, type: "dcterms:W3CDTF",
          )
          props.created ||= Ooxml::Types::DctermsCreatedType.new(
            value: now, type: "dcterms:W3CDTF",
          )
        end

        # -- builders for settings defaults --

        def calculate_document_statistics
          DocumentStatistics.new(package).calculate
        end

        def build_compat
          Wordprocessingml::Compat.new(
            use_fe_layout: Wordprocessingml::UseFELayout.new,
            compatSetting: [
              Wordprocessingml::CompatSetting.new(
                name: "compatibilityMode",
                uri: "http://schemas.microsoft.com/office/word",
                val: profile.compat_mode,
              ),
              Wordprocessingml::CompatSetting.new(
                name: "overrideTableStyleFontSizeAndJustification",
                uri: "http://schemas.microsoft.com/office/word",
                val: "1",
              ),
              Wordprocessingml::CompatSetting.new(
                name: "enableOpenTypeFeatures",
                uri: "http://schemas.microsoft.com/office/word",
                val: "1",
              ),
              Wordprocessingml::CompatSetting.new(
                name: "doNotFlipMirrorIndents",
                uri: "http://schemas.microsoft.com/office/word",
                val: "1",
              ),
              Wordprocessingml::CompatSetting.new(
                name: "differentiateMultirowTableHeaders",
                uri: "http://schemas.microsoft.com/office/word",
                val: "1",
              ),
              Wordprocessingml::CompatSetting.new(
                name: "useWord2013TrackBottomHyphenation",
                uri: "http://schemas.microsoft.com/office/word",
                val: "0",
              ),
            ],
          )
        end

        def build_rsids(rsid)
          root = "00#{hex_derive('rsid_root', 3)}"
          Wordprocessingml::Rsids.new(
            rsid_root: Wordprocessingml::RsidRoot.new(val: root),
            rsid: [Wordprocessingml::Rsid.new(val: rsid)],
          )
        end

        def build_math_pr
          Wordprocessingml::MathPr.new(
            **math_pr_font_defaults, **math_pr_margin_defaults,
            **math_pr_layout_defaults
          )
        end

        def math_pr_font_defaults
          {
            math_font: Wordprocessingml::MathFont.new(val: "Cambria Math"),
            brk_bin: Wordprocessingml::BrkBin.new(val: "before"),
            brk_bin_sub: Wordprocessingml::BrkBinSub.new(val: "--"),
          }
        end

        def math_pr_margin_defaults
          {
            small_frac: Wordprocessingml::SmallFrac.new(val: "0"),
            disp_def: Wordprocessingml::DispDef.new,
            l_margin: Wordprocessingml::LMargin.new(val: "0"),
            r_margin: Wordprocessingml::RMargin.new(val: "0"),
          }
        end

        def math_pr_layout_defaults
          {
            def_jc: Wordprocessingml::DefJc.new(val: "centerGroup"),
            wrap_indent: Wordprocessingml::WrapIndent.new(val: "1440"),
            int_lim: Wordprocessingml::IntLim.new(val: "subSup"),
            nary_lim: Wordprocessingml::NaryLim.new(val: "undOvr"),
          }
        end

        def build_clr_scheme_mapping
          Wordprocessingml::ClrSchemeMapping.new(
            bg1: "light1", t1: "dark1", bg2: "light2", t2: "dark2",
            accent1: "accent1", accent2: "accent2", accent3: "accent3",
            accent4: "accent4", accent5: "accent5", accent6: "accent6",
            hyperlink: "hyperlink", followed_hyperlink: "followedHyperlink"
          )
        end

        # -- builders for styles defaults --

        def build_doc_defaults
          Wordprocessingml::DocDefaults.new(
            rPrDefault: Wordprocessingml::RPrDefault.new(rPr: build_doc_rpr),
            pPrDefault: Wordprocessingml::PPrDefault.new(pPr: build_doc_ppr),
          )
        end

        def build_doc_rpr
          Wordprocessingml::RunProperties.new(
            fonts: Properties::RunFonts.new(
              ascii_theme: "minorHAnsi", east_asia_theme: "minorEastAsia",
              h_ansi_theme: "minorHAnsi", cs_theme: "minorBidi"
            ),
            **run_property_defaults,
          )
        end

        def run_property_defaults
          {
            kerning: Properties::Kerning.new(value: 2), size: Properties::FontSize.new(value: 24),
            size_cs: Properties::FontSize.new(value: 24),
            language: Properties::Language.new(
              val: profile.lang, east_asia: profile.east_asia_lang, bidi: profile.bidi_lang,
            ),
            ligatures: Uniword::Wordprocessingml2010::Ligatures.new(val: "standardContextual")
          }
        end

        def build_doc_ppr
          Wordprocessingml::ParagraphProperties.new(
            spacing: Properties::Spacing.new(after: 160, line: 278,
                                             line_rule: "auto"),
          )
        end

        def build_latent_styles
          config = load_latent_styles_config
          return Wordprocessingml::LatentStyles.new(count: 0) unless config

          build_configured_latent_styles(config)
        end

        def build_configured_latent_styles(config)
          Wordprocessingml::LatentStyles.new(
            def_locked_state: config["defLockedState"],
            def_ui_priority: config["defUIPriority"].to_i,
            def_semi_hidden: config["defSemiHidden"], def_unhide_when_used: config["defUnhideWhenUsed"],
            def_q_format: config["defQFormat"], count: config["count"].to_i,
            lsd_exception: build_latent_style_exceptions(config)
          )
        end

        def build_latent_style_exceptions(config)
          (config["exceptions"] || []).map do |ex|
            Wordprocessingml::LatentStylesException.new(latent_style_attrs(ex))
          end
        end

        # Optional attributes are only present when the config carries
        # them; key order follows the schema (ranking, visibility, lock).
        def latent_style_attrs(exception)
          { name: exception["name"] }
            .merge(latent_style_ranking(exception))
            .merge(latent_style_visibility(exception))
            .merge(latent_style_lock(exception))
        end

        def latent_style_ranking(exception)
          ranking = {}
          ranking[:ui_priority] = exception["uiPriority"].to_i if exception["uiPriority"]
          ranking[:q_format] = exception["qFormat"] if exception["qFormat"]

          ranking
        end

        def latent_style_visibility(exception)
          visibility = {}
          visibility[:semi_hidden] = exception["semiHidden"] if exception["semiHidden"]
          visibility[:unhide_when_used] = exception["unhideWhenUsed"] if exception["unhideWhenUsed"]

          visibility
        end

        def latent_style_lock(exception)
          exception["locked"] ? { locked: exception["locked"] } : {}
        end

        # -- default styles --

        def ensure_default_styles(styles)
          style_ids = styles.styles.to_set(&:id)

          ensure_normal_style(styles, style_ids)
          ensure_default_paragraph_font_style(styles, style_ids)
          ensure_semi_hidden_on_dpf(styles)
          ensure_table_normal_style(styles, style_ids)
          ensure_no_list_style(styles, style_ids)
        end

        def ensure_normal_style(styles, style_ids)
          return if style_ids.include?("Normal")

          styles.add_style(Wordprocessingml::Style.new(
                             type: "paragraph", default: true, styleId: "Normal",
                             name: Wordprocessingml::StyleName.new(val: "Normal"),
                             qFormat: Properties::QuickFormat.new
                           ))
        end

        def ensure_default_paragraph_font_style(styles, style_ids)
          return if style_ids.include?("DefaultParagraphFont")

          styles.add_style(Wordprocessingml::Style.new(
                             type: "character", default: true,
                             styleId: "DefaultParagraphFont",
                             name: Wordprocessingml::StyleName.new(val: "Default Paragraph Font"),
                             uiPriority: Wordprocessingml::UiPriority.new(val: 1),
                             semiHidden: Wordprocessingml::SemiHidden.new,
                             unhideWhenUsed: Wordprocessingml::UnhideWhenUsed.new
                           ))
        end

        def ensure_semi_hidden_on_dpf(styles)
          dpf = styles.styles.find { |s| s.id == "DefaultParagraphFont" }
          return if !dpf || dpf.semiHidden || builder_managed?

          dpf.semiHidden = Wordprocessingml::SemiHidden.new
          ensure_element_in_order(dpf, "semiHidden", after: "uiPriority")
          record_fix(FixCodes::SEMI_HIDDEN_ADDED,
                     "Added semiHidden to DefaultParagraphFont style",
                     part: "word/styles.xml")
        end

        def ensure_table_normal_style(styles, style_ids)
          return if style_ids.include?("TableNormal")

          styles.add_style(Wordprocessingml::Style.new(
                             type: "table", default: true, styleId: "TableNormal",
                             name: Wordprocessingml::StyleName.new(val: "Normal Table"),
                             uiPriority: Wordprocessingml::UiPriority.new(val: 99),
                             semiHidden: Wordprocessingml::SemiHidden.new,
                             unhideWhenUsed: Wordprocessingml::UnhideWhenUsed.new,
                             tblPr: build_table_normal_tbl_pr
                           ))
        end

        def build_table_normal_tbl_pr
          Wordprocessingml::TableProperties.new(
            table_indent: Properties::TableIndent.new(value: 0, type: "dxa"),
            table_cell_margin: build_table_cell_margins,
          )
        end

        def build_table_cell_margins
          Properties::TableCellMargin.new(
            top: Properties::Margin.new(w: 0, type: "dxa"),
            left: Properties::Margin.new(w: 108, type: "dxa"),
            bottom: Properties::Margin.new(w: 0, type: "dxa"),
            right: Properties::Margin.new(w: 108, type: "dxa"),
          )
        end

        def ensure_no_list_style(styles, style_ids)
          return if style_ids.include?("NoList")

          styles.add_style(Wordprocessingml::Style.new(
                             type: "numbering", default: true, styleId: "NoList",
                             name: Wordprocessingml::StyleName.new(val: "No List"),
                             uiPriority: Wordprocessingml::UiPriority.new(val: 99),
                             semiHidden: Wordprocessingml::SemiHidden.new,
                             unhideWhenUsed: Wordprocessingml::UnhideWhenUsed.new
                           ))
        end

        # -- profile font names --

        def font_names_for_profile
          fs = profile.system.font_scheme
          east_asia = east_asian_fonts(profile.locale)

          [fs&.minor_font, east_asia[:font], "Times New Roman",
           east_asia[:light], fs&.major_font].compact.uniq
        end

        # East Asian font names, with zh-CN fallbacks when unset.
        def east_asian_fonts(loc)
          fonts = { font: loc&.east_asian_font, light: loc&.east_asian_light_font }

          if loc.east_asia_lang == "zh-CN"
            fonts[:font] ||= "DengXian"
            fonts[:light] ||= "DengXian Light"
          end

          fonts
        end
      end
    end
  end
end
