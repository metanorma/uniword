# frozen_string_literal: true

module Uniword
  module Wordprocessingml
    # Shared table structure defaults.
    #
    # Provides canonical values for table look, grid, and cell width defaults
    # used by both builder and reconciler.
    module TableDefaults
      DEFAULT_TABLE_LOOK = Properties::TableLook.new(
        val: "04A0",
        first_row: 1,
        last_row: 0,
        first_column: 1,
        last_column: 0,
        no_h_band: 0,
        no_v_band: 1,
      ).freeze

      def self.default_table_look
        Properties::TableLook.new(
          val: DEFAULT_TABLE_LOOK.val,
          first_row: DEFAULT_TABLE_LOOK.first_row,
          last_row: DEFAULT_TABLE_LOOK.last_row,
          first_column: DEFAULT_TABLE_LOOK.first_column,
          last_column: DEFAULT_TABLE_LOOK.last_column,
          no_h_band: DEFAULT_TABLE_LOOK.no_h_band,
          no_v_band: DEFAULT_TABLE_LOOK.no_v_band,
        )
      end

      LOOK_ATTRIBUTES = %i[
        val first_row last_row first_column last_column no_h_band no_v_band
      ].freeze

      def self.fill_missing_table_look(look)
        LOOK_ATTRIBUTES.each do |attribute|
          next if look.method(attribute).call

          look.method(:"#{attribute}=").call(
            DEFAULT_TABLE_LOOK.method(attribute).call,
          )
        end
        look
      end
    end
  end
end
