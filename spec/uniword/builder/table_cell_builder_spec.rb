# frozen_string_literal: true

require_relative "../../../lib/uniword/wordprocessingml/v_merge"
require "tmpdir"

RSpec.describe Uniword::Wordprocessingml::VMerge do
  %w[restart continue].push(nil).each do |value|
    it "round-trips #{value || 'an omitted merge value'}" do
      attribute = value ? %( w:val="#{value}") : ""
      xml = %(<w:vMerge xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"#{attribute}/>)

      expect(described_class.from_xml(xml).to_xml).to be_xml_equivalent_to(xml)
    end
  end
end

RSpec.describe Uniword::Builder::TableCellBuilder do
  subject(:builder) { described_class.new }

  it "serializes a row span as a merge restart" do
    expect(builder.row_span(3).build.to_xml)
      .to include('<w:vMerge w:val="restart"/>')
  end

  it "serializes a continuation without a merge value" do
    expect(builder.row_span_continue.build.to_xml).to include("<w:vMerge/>")
  end

  it "preserves restart and bare continuation when reopening and saving a DOCX" do
    document = Uniword::Builder::DocumentBuilder.new
    document.table do |table|
      table.row { |row| row.cell { |cell| cell.row_span(2) << "Merged" } }
      table.row { |row| row.cell(&:row_span_continue) }
    end

    Dir.mktmpdir do |dir|
      original = File.join(dir, "merged.docx")
      saved = File.join(dir, "saved.docx")
      document.save(original)
      Uniword::Builder::DocumentBuilder.from_file(original).save(saved)

      xml = Zip::File.open(saved) { |zip| zip.read("word/document.xml") }
      expect(xml.scan(/<w:vMerge\b[^>]*\/>/))
        .to eq(['<w:vMerge w:val="restart"/>', "<w:vMerge/>"])
    end
  end

  %w[restart continue].push(nil).each do |value|
    it "round-trips cell properties with #{value || 'an omitted merge value'}" do
      attribute = value ? %( w:val="#{value}") : ""
      xml = <<~XML
        <w:tcPr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:vMerge#{attribute}/>
        </w:tcPr>
      XML

      properties = Uniword::Wordprocessingml::TableCellProperties.from_xml(xml)
      expect(properties.to_xml).to be_xml_equivalent_to(xml)
    end
  end
end
