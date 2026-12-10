# frozen_string_literal: true

require "spec_helper"
require "uniword/builder"
require "uniword/wordprocessingml/section_type"

RSpec.describe Uniword::Wordprocessingml::SectionType do
  it "round-trips an odd-page section type" do
    xml = <<~XML
      <w:type xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" w:val="oddPage"/>
    XML

    expect(described_class.from_xml(xml).to_xml).to be_xml_equivalent_to(xml)
  end
end

RSpec.describe Uniword::Builder::SectionBuilder do
  it "inherits from BaseBuilder" do
    expect(described_class).to be < Uniword::Builder::BaseBuilder
  end

  it "creates a SectionProperties by default" do
    s = described_class.new
    expect(s.model).to be_a(Uniword::Wordprocessingml::SectionProperties)
  end

  describe "#page_size" do
    it "sets width and height" do
      s = described_class.new
      s.page_size(width: 12_240, height: 15_840)
      expect(s.model.page_size.width).to eq(12_240)
      expect(s.model.page_size.height).to eq(15_840)
    end

    it "sets landscape orientation" do
      s = described_class.new
      s.page_size(orientation: "landscape")
      expect(s.model.page_size.orientation).to eq("landscape")
    end
  end

  describe "#margins" do
    it "sets all margins" do
      s = described_class.new
      s.margins(top: 720, bottom: 720, left: 1440, right: 1440)
      expect(s.model.page_margins.top).to eq(720)
      expect(s.model.page_margins.left).to eq(1440)
    end
  end

  describe "#columns" do
    it "sets column count and spacing" do
      s = described_class.new
      s.columns(count: 2, spacing: 360)
      expect(s.model.columns.num).to eq(2)
      expect(s.model.columns.space).to eq(360)
    end
  end

  describe "#page_numbering" do
    it "sets start and format" do
      s = described_class.new
      s.page_numbering(start: 1, format: "lowerRoman")
      expect(s.model.page_numbering.start).to eq(1)
      expect(s.model.page_numbering.format).to eq("lowerRoman")
    end
  end

  describe "#header / #footer" do
    it "creates a header reference" do
      s = described_class.new
      hf = s.header(type: "default") { |h| h << "Header text" }
      expect(hf).to be_a(Uniword::Builder::HeaderFooterBuilder)
      expect(s.model.header_references.size).to eq(1)
    end

    it "creates a footer reference" do
      s = described_class.new
      s.footer(type: "first") { |f| f << "Footer" }
      expect(s.model.footer_references.size).to eq(1)
    end
  end

  describe "#from_model" do
    it "wraps an existing SectionProperties" do
      model = Uniword::Wordprocessingml::SectionProperties.new
      s = described_class.from_model(model)
      expect(s.model).to eq(model)
    end
  end
end

RSpec.describe Uniword::Wordprocessingml::SectionProperties do
  %w[oddPage continuous].each do |type|
    it "round-trips #{type} as a child element" do
      xml = <<~XML
        <w:sectPr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:type w:val="#{type}"/>
        </w:sectPr>
      XML

      section = described_class.from_xml(xml)
      expect(section.type.value).to eq(type)
      expect(section.to_xml).to be_xml_equivalent_to(xml)
    end
  end

  it "can read a legacy sectPr carrying the invalid val attribute" do
    xml = <<~XML
      <w:sectPr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" w:val="oddPage"/>
    XML

    section = described_class.from_xml(xml)
    expect(section.type).to be_nil
    expect(section.to_xml).not_to include("oddPage")
  end
end

RSpec.describe Uniword::Builder::DocumentBuilder, "#section_break" do
  it "round-trips distinct default, even and first headers per section" do
    doc = described_class.new
    types = %w[default even first]
    doc.paragraph("Cover")
    doc.section_break(type: "oddPage") do |section|
      types.each { |type| section.header(type: type) { |h| h << "Cover #{type}" } }
    end
    doc.paragraph("Body")
    doc.section do |section|
      types.each { |type| section.header(type: type) { |h| h << "Body #{type}" } }
    end

    Dir.mktmpdir do |dir|
      path = File.join(dir, "sections.docx")
      doc.save(path)
      loaded = Uniword.load(path)
      sections = [
        loaded.body.paragraphs.filter_map { |p| p.properties&.section_properties }.fetch(0),
        loaded.body.section_properties,
      ]
      parts = loaded.header_footer_parts.of_kind(:header)
      expect(parts.map(&:target).uniq.size).to eq(6)
      content_by_id = parts.to_h { |part| [part.r_id, part.paragraphs.first.text] }
      actual = sections.map do |section|
        section.header_references.to_h { |ref| [ref.type, content_by_id.fetch(ref.r_id)] }
      end
      expected = %w[Cover Body].map do |name|
        types.to_h { |type| [type, "#{name} #{type}"] }
      end
      expect(actual).to eq(expected)
    end
  end
end

RSpec.describe Uniword::Builder::DocumentBuilder, "#header then #section" do
  it "replaces the document header and footer with the final section ones" do
    doc = described_class.new
    doc.header { |h| h << "Doc header" }
    doc.footer { |f| f << "Doc footer" }
    doc.paragraph("Body")
    doc.section do |section|
      section.header { |h| h << "Section header" }
      section.footer { |f| f << "Section footer" }
    end

    Dir.mktmpdir do |dir|
      path = File.join(dir, "replaced.docx")
      doc.save(path)
      loaded = Uniword.load(path)
      section = loaded.body.section_properties
      referenced = (section.header_references + section.footer_references).map(&:r_id)
      parts = loaded.header_footer_parts

      expect(parts.map(&:r_id)).to match_array(referenced)
      expect(parts.map { |part| part.paragraphs.first.text })
        .to contain_exactly("Section header", "Section footer")
    end
  end
end

RSpec.describe Uniword::Builder::DocumentBuilder, "#section" do
  let(:doc) { described_class.new }

  before do
    doc.paragraph("Cover")
    doc.section_break do |section|
      section.header { |h| h << "Cover header" }
      section.footer { |f| f << "Cover footer" }
    end
    doc.paragraph("Body")
  end

  def section_part_texts
    Dir.mktmpdir do |dir|
      path = File.join(dir, "mixed-sections.docx")
      doc.save(path)
      loaded = Uniword.load(path)
      parts = loaded.header_footer_parts.to_h { |part| [part.r_id, part.paragraphs.first.text] }
      first = loaded.body.paragraphs.filter_map { |p| p.properties&.section_properties }.fetch(0)
      [first, loaded.body.section_properties].map do |section|
        (section.header_references + section.footer_references).map do |ref|
          parts.fetch(ref.r_id)
        end
      end
    end
  end

  it "keeps section parts separate from document headers and footers" do
    doc.header { |h| h << "Draft header" }
    doc.footer { |f| f << "Draft footer" }
    doc.header { |h| h << "Body header" }
    doc.footer { |f| f << "Body footer" }

    expect(section_part_texts).to eq([
                                       ["Cover header", "Cover footer"], ["Body header", "Body footer"]
                                     ])
  end

  it "keeps earlier parts when a repeated section call sets final headers and footers" do
    doc.section do |section|
      section.header { |h| h << "Draft header" }
      section.footer { |f| f << "Draft footer" }
    end
    doc.section do |section|
      section.header { |h| h << "Body header" }
      section.footer { |f| f << "Body footer" }
    end

    expect(section_part_texts).to eq([
                                       ["Cover header", "Cover footer"], ["Body header", "Body footer"]
                                     ])
  end
end
