# frozen_string_literal: true

require_relative "../../../lib/uniword/wordprocessingml/v_merge"

RSpec.describe Uniword::Wordprocessingml::VMerge do
  %w[restart continue].push(nil).each do |value|
    it "round-trips #{value || 'an omitted merge value'}" do
      attribute = value ? %( w:val="#{value}") : ""
      xml = %(<w:vMerge xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"#{attribute}/>)

      expect(described_class.from_xml(xml).to_xml).to be_xml_equivalent_to(xml)
    end
  end
end
