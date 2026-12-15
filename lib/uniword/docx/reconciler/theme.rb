# frozen_string_literal: true

module Uniword
  module Docx
    class Reconciler
      # Theme creation and repair.
      #
      # Creates default theme when missing (profile-dependent) and
      # repairs broken fmtScheme on loaded documents.
      module Theme
        LINE_WIDTHS = [9525, 25400, 38100].freeze

        def reconcile_theme
          return unless profile && !package.theme

          theme_name = profile.system.default_theme_name
          return unless theme_name

          apply_default_theme(theme_name)
        end

        def apply_default_theme(theme_name)
          friendly = Themes::Theme.load(theme_name)
          word_theme = friendly.to_word_theme
          word_theme.name = "Office Theme"
          package.theme = word_theme
          record_fix(FixCodes::THEME_CREATED,
                     "Created default theme with complete fmtScheme",
                     part: "word/theme/theme1.xml")
        rescue ArgumentError
          nil
        end

        def repair_theme
          fmt = theme_fmt_scheme
          return unless fmt

          repaired = repair_fmt_scheme(fmt)
          return unless repaired

          record_fix(FixCodes::THEME_CREATED,
                     "Repaired theme fmtScheme with minimum required content",
                     part: "word/theme/theme1.xml")
        end

        def theme_fmt_scheme
          package.theme&.theme_elements&.fmt_scheme
        end

        def repair_fmt_scheme(fmt)
          fill_repaired = repair_fill_lists(fmt)
          line_repaired = repair_line_list(fmt)
          effect_repaired = repair_effect_list(fmt)
          fill_repaired || line_repaired || effect_repaired
        end

        def repair_fill_lists(fmt)
          repaired = false
          if count_fill_styles(fmt.fill_style_lst) < 2
            ensure_minimal_fill_list(fmt)
            repaired = true
          end
          if count_fill_styles(fmt.bg_fill_style_lst) < 2
            ensure_minimal_bg_fill_list(fmt)
            repaired = true
          end
          repaired
        end

        def repair_line_list(fmt)
          return unless count_line_styles(fmt.ln_style_lst) < 3

          ensure_minimal_line_list(fmt)
          true
        end

        def repair_effect_list(fmt)
          return unless count_effect_styles(fmt.effect_style_lst) < 3

          ensure_minimal_effect_list(fmt)
          true
        end

        private

        def count_fill_styles(lst)
          return 0 unless lst

          (lst.solid_fills || []).size + (lst.gradient_fills || []).size +
            (lst.blip_fills || []).size
        end

        def count_line_styles(lst)
          return 0 unless lst

          (lst.lines || []).size
        end

        def count_effect_styles(lst)
          return 0 unless lst

          (lst.effect_styles || []).size
        end

        def ensure_minimal_fill_list(fmt)
          fmt.fill_style_lst =
            ensure_minimal_solid_fills(
              Drawingml::FillStyleList, fmt.fill_style_lst
            )
        end

        def ensure_minimal_bg_fill_list(fmt)
          fmt.bg_fill_style_lst =
            ensure_minimal_solid_fills(
              Drawingml::BackgroundFillStyleList, fmt.bg_fill_style_lst
            )
        end

        # Shared fill list repair logic.
        def ensure_minimal_solid_fills(lst_class, current_lst)
          lst = current_lst || lst_class.new
          fills = Array(lst.solid_fills).dup
          fills << minimal_solid_fill(fills.size + 1) while fills.size < 2
          lst.solid_fills = fills
          lst
        end

        def minimal_solid_fill(accent_index)
          Drawingml::SolidFill.new(
            scheme_clr: Drawingml::SchemeColor.new(
              val: "accent#{accent_index}",
            ),
          )
        end

        def ensure_minimal_line_list(fmt)
          lst = fmt.ln_style_lst || Drawingml::LineStyleList.new
          lines = Array(lst.lines).dup
          lines << minimal_line(lines.size) while lines.size < 3
          lst.lines = lines
          fmt.ln_style_lst = lst
        end

        def minimal_line(index)
          Drawingml::LineProperties.new(
            width: LINE_WIDTHS[index] || 9525,
            solid_fill: Drawingml::SolidFill.new(
              scheme_clr: Drawingml::SchemeColor.new(val: "accent#{index + 1}"),
            ),
          )
        end

        def ensure_minimal_effect_list(fmt)
          lst = fmt.effect_style_lst || Drawingml::EffectStyleList.new
          styles = Array(lst.effect_styles).dup
          while styles.size < 3
            styles << Drawingml::EffectStyle.new
          end
          lst.effect_styles = styles
          fmt.effect_style_lst = lst
        end
      end
    end
  end
end
