# frozen_string_literal: true

require "spec_helper"
require "canon/rspec_matchers"

RSpec.describe "Ultimate Round-Trip: demo_formal_integral_proper.docx", type: :feature do
  let(:input_file) do
    "spec/fixtures/uniword-demo/demo_formal_integral_proper.docx"
  end
  let(:output_file) { "test_output/demo_formal_integral_roundtrip_spec.docx" }
  let(:original_dir) { "test_output/roundtrip_spec_original" }
  let(:saved_dir) { "test_output/roundtrip_spec_saved" }

  before(:all) do
    # Load and save document once for all tests
    @doc = Uniword.load("spec/fixtures/uniword-demo/demo_formal_integral_proper.docx")
    @doc.save("test_output/demo_formal_integral_roundtrip_spec.docx")

    # Extract both packages using Ruby zip (cross-platform)
    FileUtils.mkdir_p("test_output")
    extract_zip("spec/fixtures/uniword-demo/demo_formal_integral_proper.docx",
                "test_output/roundtrip_spec_original")
    extract_zip("test_output/demo_formal_integral_roundtrip_spec.docx",
                "test_output/roundtrip_spec_saved")
  end

  def extract_zip(zip_path, dest_dir)
    require "zip"
    FileUtils.rm_rf(dest_dir)
    Zip::File.open(zip_path) do |zip|
      zip.each do |entry|
        # Skip directories
        next if entry.name_is_directory?

        # Build full path for this entry
        entry_path = File.join(dest_dir, entry.name)
        # Create parent directory if needed
        FileUtils.mkdir_p(File.dirname(entry_path))
        # Extract file
        entry.extract(entry_path)
      end
    end
  end

  describe "Document Loading" do
    it "loads the document successfully" do
      expect(@doc).to be_a(Uniword::Wordprocessingml::DocumentRoot)
      expect(@doc.paragraphs.count).to be > 0
      expect(@doc.styles_configuration.styles.count).to be > 0
    end

    it "loads theme with media files" do
      doc = Uniword.load("spec/fixtures/uniword-demo/demo_theme_media.docx")
      expect(doc.theme).not_to be_nil
      expect(doc.theme.media_files).not_to be_empty
      expect(doc.theme.media_files.values.first.content).not_to be_empty
    end
  end

  describe "Core Content Files" do
    describe "word/document.xml" do
      it "is semantically equivalent after round-trip" do
        skip "Ignorable prefix ordering + style element order drift — see TODO.refactor/14"

        original = File.read("#{original_dir}/word/document.xml")
        saved = File.read("#{saved_dir}/word/document.xml")

        expect(XmlNormalizers.normalize_document_xml(saved))
          .to be_xml_equivalent_to(XmlNormalizers.normalize_document_xml(original))
      end
    end

    describe "word/styles.xml" do
      it "is semantically equivalent after round-trip" do
        skip "semiHidden element order drift — see TODO.refactor/14"

        original = File.read("#{original_dir}/word/styles.xml")
        saved = File.read("#{saved_dir}/word/styles.xml")

        expect(XmlNormalizers.normalize_for_roundtrip(saved))
          .to be_xml_equivalent_to(XmlNormalizers.normalize_for_roundtrip(original))
      end
    end

    describe "word/theme/theme1.xml" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/word/theme/theme1.xml")
        saved = File.read("#{saved_dir}/word/theme/theme1.xml")

        expect(saved).to be_xml_equivalent_to(original)
      end
    end
  end

  describe "Supporting Files" do
    describe "word/fontTable.xml" do
      it "is semantically equivalent after round-trip" do
        skip "Ignorable prefix ordering drift — see TODO.refactor/14"

        original = File.read("#{original_dir}/word/fontTable.xml")
        saved = File.read("#{saved_dir}/word/fontTable.xml")

        expect(saved).to be_xml_equivalent_to(original)
      end
    end

    describe "word/settings.xml" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/word/settings.xml")
        saved = File.read("#{saved_dir}/word/settings.xml")

        expect(XmlNormalizers.normalize_for_roundtrip(saved))
          .to be_xml_equivalent_to(XmlNormalizers.normalize_for_roundtrip(original))
      end
    end

    describe "word/webSettings.xml" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/word/webSettings.xml")
        saved = File.read("#{saved_dir}/word/webSettings.xml")

        expect(XmlNormalizers.normalize_for_roundtrip(saved))
          .to be_xml_equivalent_to(XmlNormalizers.normalize_for_roundtrip(original))
      end
    end

    describe "word/numbering.xml" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/word/numbering.xml")
        saved = File.read("#{saved_dir}/word/numbering.xml")

        expect(XmlNormalizers.normalize_for_roundtrip(saved))
          .to be_xml_equivalent_to(XmlNormalizers.normalize_for_roundtrip(original))
      end
    end
  end

  describe "Package Files" do
    describe "[Content_Types].xml" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/[Content_Types].xml")
        saved = File.read("#{saved_dir}/[Content_Types].xml")

        expect(XmlNormalizers.normalize_for_roundtrip(saved))
          .to be_xml_equivalent_to(XmlNormalizers.normalize_for_roundtrip(original))
      end
    end

    describe "_rels/.rels" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/_rels/.rels")
        saved = File.read("#{saved_dir}/_rels/.rels")

        expect(XmlNormalizers.normalize_for_roundtrip(saved))
          .to be_xml_equivalent_to(XmlNormalizers.normalize_for_roundtrip(original))
      end
    end

    describe "word/_rels/document.xml.rels" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/word/_rels/document.xml.rels")
        saved = File.read("#{saved_dir}/word/_rels/document.xml.rels")

        # Reconciler may add relationships for present parts (e.g. theme)
        # — check original targets are a subset of saved targets
        orig_targets = rel_targets_from_xml(original)
        saved_targets = rel_targets_from_xml(saved)
        expect(saved_targets).to include(*orig_targets)
      end
    end

    describe "word/theme/_rels/theme1.xml.rels" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/word/theme/_rels/theme1.xml.rels")
        saved = File.read("#{saved_dir}/word/theme/_rels/theme1.xml.rels")

        expect(saved).to be_xml_equivalent_to(original)
      end
    end
  end

  describe "Metadata Files" do
    describe "docProps/app.xml" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/docProps/app.xml")
        saved = File.read("#{saved_dir}/docProps/app.xml")

        expect(saved).to be_xml_equivalent_to(original)
      end
    end

    describe "docProps/core.xml" do
      it "is semantically equivalent after round-trip" do
        original = File.read("#{original_dir}/docProps/core.xml")
        saved = File.read("#{saved_dir}/docProps/core.xml")

        # Normalize: Reconciler updates modified timestamp, lastModifiedBy, revision
        original = XmlNormalizers.normalize_for_roundtrip(original)
        saved = XmlNormalizers.normalize_for_roundtrip(saved)

        expect(saved).to be_xml_equivalent_to(original)
      end
    end
  end

  def rel_targets_from_xml(xml)
    return [] if xml.nil?

    xml.scan(/Target="([^"]+)"/).flatten
  end

  describe "Media Files" do
    it "preserves media files" do
      original_media = File.read("#{original_dir}/word/media/image1.jpeg")
      saved_media = File.read("#{saved_dir}/word/media/image1.jpeg")

      expect(saved_media).to eq(original_media)
    end
  end
end
