# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe Uniword::Assembly::SectionImporter do
  let(:target) { empty_package }
  let(:source) { source_package("First", 12000, "sample.png") }
  let(:section) { source.document.body.section_properties }
  let(:importer) { described_class.new(source: source, target: target) }
  let(:temp_dir) { Dir.mktmpdir("section-importer") }

  after do
    Dir.glob(File.join(temp_dir, "*.docx")).each { |path| safe_rm_f(path) }
    FileUtils.remove_entry(temp_dir)
  end

  def empty_package
    Uniword::Docx::Package.new(
      document: Uniword::Wordprocessingml::DocumentRoot.new(
        body: Uniword::Wordprocessingml::Body.new,
      ),
    )
  end

  def paragraph(text)
    Uniword::Wordprocessingml::Paragraph.new(
      runs: [Uniword::Wordprocessingml::Run.new(text: text)],
    )
  end

  def source_package(label, width, image)
    package = empty_package
    package.document.body.paragraphs << paragraph(label)
    package.document.body.section_properties =
      Uniword::Wordprocessingml::SectionProperties.new(
        page_size: Uniword::Wordprocessingml::PageSize.new(
          width: width, height: 16000,
        ),
      )
    %i[header footer].each do |kind|
      add_part(package, kind, label)
    end
    package.document.image_parts["logo"] = Uniword::Docx::ImagePart.new(
      target: "media/image1.png", content_type: "image/png",
      data: File.binread(File.join(FIXTURES_DIR, image))
    )
    # Allocate document references exactly as a real source save does.
    package.to_zip_content
    package
  end

  def add_part(package, kind, label)
    model = if kind == :header
              Uniword::Wordprocessingml::Header
            else
              Uniword::Wordprocessingml::Footer
            end
    root = kind == :header ? "hdr" : "ftr"
    rel_namespace = Uniword::Ooxml::PartRegistry::OFFICE_REL_BASE
    content = model.from_xml(<<~XML)
      <w:#{root}
        xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        xmlns:r="#{rel_namespace}"
        xmlns:v="urn:schemas-microsoft-com:vml">
        <w:p><w:r><w:t>#{label} #{kind}</w:t></w:r>
          <w:r><w:pict><v:shape id="logo" style="width:10pt;height:10pt">
            <v:imagedata r:id="rId1"/>
          </v:shape></w:pict></w:r></w:p>
      </w:#{root}>
    XML
    package.document.header_footer_parts << Uniword::Docx::HeaderFooterPart.new(
      kind: kind, type: "default", target: "#{kind}1.xml", content: content,
    )
    rels = Uniword::Ooxml::Relationships::PackageRelationships.new(
      relationships: [Uniword::Ooxml::Relationships::PackageRelationship.new(
        id: "rId1", target: "media/image1.png",
        type: Uniword::Ooxml::PartRegistry.find_by_key(:image).rel_type
      )],
    )
    path = "word/_rels/#{kind}1.xml.rels"
    package.raw_parts[path] = Uniword::Docx::RawPart.new(
      path: path, content: rels.to_xml,
      content_type: Uniword::Ooxml::PartRegistry.find_by_key(:rels).content_type
    )
  end

  def round_trip(package, filename)
    path = File.join(temp_dir, filename)
    package.to_file(path)
    Uniword::Docx::Package.from_file(path)
  end

  def section_texts(package, sect_pr)
    %i[header footer].map do |kind|
      ref = sect_pr.public_send(:"#{kind}_references").first
      rel = package.document_rels.relationships.find do |item|
        item.id == ref.r_id.to_s
      end
      part = package.document.header_footer_parts.find do |item|
        item.target == rel.target
      end
      part.paragraphs.first.runs.first.text_string
    end
  end

  def edit_header_relationships
    raw = source.raw_parts["word/_rels/header1.xml.rels"]
    rels = Uniword::Ooxml::Relationships::PackageRelationships
      .from_xml(raw.content)
    yield rels.relationships
    raw.content = rels.to_xml
  end

  it "saves two imported DOCX sections with their own headers and footers" do
    first = round_trip(source, "first.docx")
    second = round_trip(
      source_package("Second", 14000, "docx_gem/replacement.png"),
      "second.docx",
    )
    first_section = described_class.new(source: first, target: target)
      .import(first.document.body.section_properties)
    last_paragraph = paragraph("First section")
    last_paragraph.properties =
      Uniword::Wordprocessingml::ParagraphProperties.new(
        section_properties: first_section,
      )
    target.document.body.paragraphs << last_paragraph
    target.document.body.paragraphs << paragraph("Second section")
    target.document.body.section_properties =
      described_class.new(source: second, target: target)
        .import(second.document.body.section_properties)

    loaded = round_trip(target, "assembled.docx")
    sections = loaded.document.body.paragraphs.filter_map do |para|
      para.properties&.section_properties
    end + [loaded.document.body.section_properties]

    expect(sections.map { |item| section_texts(loaded, item) }).to eq(
      [["First header", "First footer"], ["Second header", "Second footer"]],
    )
    expect(sections.map { |item| item.page_size.width }).to eq([12000, 14000])
  end

  it "keeps both sources' image bytes and header/footer-local references" do
    first = round_trip(source, "first.docx")
    second = round_trip(
      source_package("Second", 14000, "docx_gem/replacement.png"),
      "second.docx",
    )
    [first, second].each do |package|
      described_class.new(source: package, target: target)
        .import(package.document.body.section_properties)
    end
    loaded = round_trip(target, "images.docx")
    images = loaded.document.header_footer_parts.map do |part|
      rels = Uniword::Ooxml::Relationships::PackageRelationships.from_xml(
        loaded.raw_parts["word/_rels/#{part.target}.rels"].content,
      )
      xml = Nokogiri::XML(part.content.to_xml)
      rel_namespace = Uniword::Ooxml::PartRegistry::OFFICE_REL_BASE
      rid = xml.at_xpath("//*[local-name()='imagedata']")
        .attribute_with_ns("id", rel_namespace).value
      rel = rels.relationships.find { |item| item.id == rid }
      loaded.document.image_parts.values.find do |image|
        image.target == rel.target
      end.data
    end

    expect(images).to contain_exactly(
      File.binread(File.join(FIXTURES_DIR, "sample.png")),
      File.binread(File.join(FIXTURES_DIR, "sample.png")),
      File.binread(File.join(FIXTURES_DIR, "docx_gem/replacement.png")),
      File.binread(File.join(FIXTURES_DIR, "docx_gem/replacement.png")),
    )
    expect(loaded.document.image_parts.size).to eq(2)
  end

  it "does not mutate or share mutable content with the source" do
    original = section.to_xml
    imported = importer.import(section)
    imported.page_size.width = 999
    target.document.header_footer_parts.first.content.paragraphs.clear

    expect(section.to_xml).to eq(original)
    expect(source.document.header_footer_parts.first.paragraphs).not_to be_empty
  end

  it "retains first and even variants and shares repeated part references" do
    ref = section.header_references.first
    %w[first even].each do |type|
      section.header_references <<
        Uniword::Wordprocessingml::HeaderReference.new(
          type: type, r_id: ref.r_id,
        )
    end
    section.title_pg = Uniword::Wordprocessingml::TitlePg.new
    section.element_order = nil
    imported = importer.import(section)

    expect(imported.header_references.map(&:type)).to eq(%w[default first even])
    ids = imported.header_references.map { |item| item.r_id.to_s }
    expect(ids.uniq.size).to eq(1)
    expect(imported.title_pg).not_to be_nil
    expect(target.document.header_footer_parts.size).to eq(2)
  end

  it "allocates fresh parts and relationships on repeated imports" do
    first = importer.import(section)
    second = importer.import(section)

    expect(second.header_references.first.r_id)
      .not_to eq(first.header_references.first.r_id)
    expect(target.document.header_footer_parts.map(&:target).uniq.size).to eq(4)
    expect(target.document_rels.relationships.map(&:id).uniq.size).to eq(6)
  end

  it "copies page setup without adding absent header or footer references" do
    plain = Uniword::Wordprocessingml::SectionProperties.new(
      page_size: Uniword::Wordprocessingml::PageSize.new(width: 10000),
    )
    imported = importer.import(plain)

    expect(imported.page_size.width).to eq(10000)
    expect(imported.header_references).to be_empty
    expect(imported.footer_references).to be_empty
    expect(target.document.header_footer_parts).to be_empty
  end

  it "rejects a missing referenced part before changing the target" do
    section.footer_references.first.r_id = "missing"

    expect { importer.import(section) }
      .to raise_error(ArgumentError, /Missing footer part: missing/)
    expect(target.document.header_footer_parts).to be_empty
    expect(target.raw_parts).to be_empty
  end

  it "rejects a missing image before changing the target" do
    source.document.image_parts.delete("logo")

    expect { importer.import(section) }
      .to raise_error(ArgumentError, /Missing header\/footer image/)
    expect(target.document.header_footer_parts).to be_empty
    expect(target.raw_parts).to be_empty
  end

  it "preserves external relationships without copying their targets" do
    edit_header_relationships do |rels|
      rels << Uniword::Ooxml::Relationships::PackageRelationship.new(
        id: "link", target: "https://example.com/",
        target_mode: "External",
        type: Uniword::Ooxml::PartRegistry.find_by_key(:hyperlink).rel_type
      )
    end
    importer.import(section)
    rels = Uniword::Ooxml::Relationships::PackageRelationships.from_xml(
      target.raw_parts["word/_rels/header1.xml.rels"].content,
    )

    expect(rels.relationships.last).to have_attributes(
      id: "link", target: "https://example.com/", target_mode: "External",
      type: Uniword::Ooxml::PartRegistry.find_by_key(:hyperlink).rel_type
    )
  end

  ["/word/media/image1.png", "../word/media/image1.png"].each do |path|
    it "resolves image target #{path}" do
      edit_header_relationships { |rels| rels.first.target = path }
      importer.import(section)

      expect(target.document.image_parts.values.map(&:data)).to eq(
        [source.document.image_parts["logo"].data],
      )
    end
  end

  it "rejects unsupported internal dependencies without installing parts" do
    edit_header_relationships do |rels|
      rels.first.type =
        Uniword::Ooxml::PartRegistry.find_by_key(:chart).rel_type
    end

    expect { importer.import(section) }
      .to raise_error(ArgumentError, /Unsupported header\/footer dependency/)
    expect(target.document.header_footer_parts).to be_empty
    expect(target.document.image_parts).to be_empty
    expect(target.raw_parts).to be_empty
  end

  it "preserves existing target headers, image names and relationship IDs" do
    target.document.body.section_properties = importer.import(section)
    destination = round_trip(target, "existing.docx")
    original = destination.document.header_footer_parts.to_a
    original_ids = destination.document_rels.relationships.map(&:id)
    imported = described_class.new(source: source, target: destination)
      .import(section)

    expect(destination.document.header_footer_parts.to_a.first(2))
      .to eq(original)
    expect(original_ids)
      .not_to include(imported.header_references.first.r_id.to_s)
    expect(destination.document.image_parts.values.map(&:target))
      .to contain_exactly("media/section_image1.png",
                          "media/section_image2.png")
  end

  it "rejects image targets that escape the package" do
    edit_header_relationships { |rels| rels.first.target = "../../image.png" }

    expect { importer.import(section) }
      .to raise_error(ArgumentError, /Relationship escapes package/)
    expect(target.document.header_footer_parts).to be_empty
  end
end
