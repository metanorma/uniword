# frozen_string_literal: true

module Uniword
  module Docx
    class Reconciler
      # Table structure reconciliation.
      #
      # Ensures tables have required properties, grid, and cell widths.
      # Adds gridAfter for rows that don't cover all grid columns.
      module Tables
        def reconcile_tables
          return unless package.document&.body

          tables = package.document.body.tables
          return unless tables

          tables.each_with_index do |tbl, idx|
            if builder_managed?
              reconcile_table_cell_order_only(tbl, idx)
            else
              reconcile_single_table(tbl, idx)
            end
          end
        end

        private

        # Builder-managed path: builders create complete tables.
        # Only fix element order issues, default gridCol widths, and
        # calculate gridAfter.
        def reconcile_table_cell_order_only(tbl, _idx)
          tbl.rows&.each do |row|
            row.cells&.each do |cell|
              reconcile_table_cell_order(cell)
            end
          end
          reconcile_grid_col_widths(tbl)
          reconcile_grid_after(tbl)
        end

        def reconcile_single_table(tbl, idx)
          fixed = reconcile_table_properties(tbl)
          fixed = ensure_table_grid(tbl) || fixed

          reconcile_grid_col_widths(tbl)
          record_table_structure_fix(idx) if fixed
          reconcile_table_cells(tbl)
          reconcile_grid_after(tbl)
        end

        def reconcile_table_properties(tbl)
          fixed = ensure_table_properties(tbl)
          fixed = ensure_table_width(tbl) || fixed
          ensure_table_look(tbl) || fixed
        end

        def record_table_structure_fix(idx)
          record_fix(FixCodes::TABLE_STRUCTURE_RECONCILED,
                     "Reconciled table structure for table #{idx}",
                     part: "word/document.xml")
        end

        def reconcile_table_cells(tbl)
          tbl.rows&.each do |row|
            row.cells&.each do |cell|
              ensure_cell_properties(cell)
              reconcile_table_cell_order(cell)
            end
          end
        end

        def ensure_table_properties(tbl)
          return if tbl.properties

          tbl.properties = Wordprocessingml::TableProperties.new
          true
        end

        def ensure_table_width(tbl)
          tw = tbl.properties.table_width
          if tw.nil?
            tbl.properties.table_width = Properties::TableWidth.new(w: 0, type: "auto")
            return true
          end
          return unless tw.w.nil? || tw.type.nil?

          tw.w ||= 0
          tw.type ||= "auto"
          true
        end

        def ensure_table_look(tbl)
          look = tbl.properties.table_look
          if look.nil?
            tbl.properties.table_look = Wordprocessingml::TableDefaults.default_table_look
            return true
          end
          return unless look.val.nil?

          Wordprocessingml::TableDefaults.fill_missing_table_look(look)
          true
        end

        def ensure_table_grid(tbl)
          col_count = tbl.column_count
          grid = tbl.grid
          return build_table_grid(tbl, col_count) if grid.nil?

          resize_table_grid(grid, col_count)
        end

        def build_table_grid(tbl, col_count)
          grid_cols = Array.new(col_count) { Wordprocessingml::GridCol.new }
          tbl.grid = Wordprocessingml::TableGrid.new(columns: grid_cols)
        end

        def resize_table_grid(grid, col_count)
          current = grid.columns.size
          return if current == col_count

          if current < col_count
            (col_count - current).times { grid.columns << Wordprocessingml::GridCol.new }
          else
            grid.columns = grid.columns.first(col_count)
          end
          true
        end

        def ensure_cell_properties(cell)
          tc_pr = cell.properties
          if tc_pr.nil?
            add_missing_cell_properties(cell)
          elsif tc_pr.cell_width.nil?
            tc_pr.cell_width = cell_width_default
            record_cell_fix("Added missing tcW to table cell")
          end
        end

        def add_missing_cell_properties(cell)
          cell.properties = Wordprocessingml::TableCellProperties.new(
            cell_width: cell_width_default,
          )
          insert_element_order(cell, "tcPr", 0)
          record_cell_fix("Added missing tcPr with tcW to table cell")
        end

        def cell_width_default
          Uniword::Properties::CellWidth.new(w: 0, type: "auto")
        end

        def record_cell_fix(message)
          record_fix(FixCodes::TABLE_CELL_DEFAULTS, message,
                     part: "word/document.xml")
        end

        # Default missing gridCol widths to an equal share of the
        # section's content width (page width minus left/right margins) —
        # the same fallback Word applies, keeping the package free of
        # width-less grids. Explicit widths are kept; width-less columns
        # share the remaining width equally.
        def reconcile_grid_col_widths(tbl)
          columns = tbl.grid&.columns
          return unless columns&.any?

          missing = columns.count { |col| col.width.nil? }
          return if missing.zero?

          default_missing_widths(columns, missing)
        end

        def default_missing_widths(columns, missing)
          width = shared_column_width(columns, missing)
          columns.each { |col| col.width ||= width }
          record_fix(FixCodes::TABLE_GRID_COL_WIDTHS_DEFAULTED,
                     "Defaulted #{missing} gridCol width(s) to " \
                     "#{width} twips",
                     part: "word/document.xml")
        end

        # Equal content-width share for `missing` width-less columns
        # after explicit widths take their part.
        def shared_column_width(columns, missing)
          content = section_content_width
          explicit = columns.sum { |col| col.width || 0 }
          remainder = [content - explicit, 0].max
          (remainder.positive? ? remainder : content) / missing
        end

        # Content width (page width minus left/right margins) in twips.
        # Tables do not track section ownership, so the body-level sectPr
        # governs; falls back to US Letter defaults.
        def section_content_width
          left, right = section_side_margins
          [section_page_width - left - right, 1].max
        end

        def section_page_width
          sect_pr = package.document&.body&.section_properties
          sect_pr&.page_size&.width ||
            Wordprocessingml::PageDefaults.default_page_size.width
        end

        def section_side_margins
          margins = section_properties_margins
          defaults = Wordprocessingml::PageDefaults.default_page_margins
          [margins&.left || defaults.left, margins&.right || defaults.right]
        end

        def section_properties_margins
          section = package.document&.body&.section_properties
          section&.page_margins
        end

        def reconcile_table_cell_order(cell)
          order = cell.element_order
          return unless order && !order.empty?

          tc_pr_idx = element_index(order, "tcPr")
          first_p_idx = element_index(order, "p")
          return if tc_pr_idx.nil? || first_p_idx.nil?
          return if tc_pr_idx < first_p_idx

          order.insert(first_p_idx, order.delete_at(tc_pr_idx))
          record_cell_pr_reordered
        end

        def element_index(order, name)
          order.index { |element| element.name == name }
        end

        def record_cell_pr_reordered
          record_fix(FixCodes::TABLE_CELL_PR_REORDERED,
                     "Moved tcPr before p in table cell",
                     part: "word/document.xml")
        end

        def reconcile_grid_after(tbl)
          grid_col_count = grid_column_count(tbl)
          return unless grid_col_count.positive?

          tbl.rows&.each do |row|
            reconcile_row_grid_after(row, grid_col_count)
          end
        end

        def grid_column_count(tbl)
          tbl.grid&.columns&.size || 0
        end

        def reconcile_row_grid_after(row, grid_col_count)
          cells = row.cells
          return unless cells && !cells.empty?

          covered = covered_grid_columns(cells)
          missing = grid_col_count - covered
          return if missing <= 0

          set_row_grid_after(row, missing)
          record_grid_after_fix(missing, grid_col_count, covered)
        end

        def covered_grid_columns(cells)
          cells.sum do |cell|
            span = cell.properties&.grid_span&.value
            span&.positive? ? span : 1
          end
        end

        def set_row_grid_after(row, missing)
          row_props = row.properties
          if row_props.nil?
            add_row_grid_after(row, missing)
          elsif row_props.grid_after.nil? || row_props.grid_after.value != missing
            row_props.grid_after ||= Wordprocessingml::GridAfter.new
            row_props.grid_after.value = missing
          end
        end

        def add_row_grid_after(row, missing)
          row.properties = Wordprocessingml::TableRowProperties.new(
            grid_after: Wordprocessingml::GridAfter.new(value: missing),
          )
          insert_element_order(row, "trPr", 0)
        end

        def record_grid_after_fix(missing, grid_col_count, covered)
          record_fix(FixCodes::TABLE_ROW_GRID_AFTER,
                     "Added gridAfter=#{missing} to table row " \
                     "(grid has #{grid_col_count} cols, " \
                     "row covers #{covered})",
                     part: "word/document.xml")
        end
      end
    end
  end
end
