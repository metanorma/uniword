# frozen_string_literal: true

require "spec_helper"

RSpec.describe Uniword::Wordprocessingml::TrackChanges do
  it "round-trips through XML" do
    element = described_class.new
    xml = element.to_xml
    expect(xml).to include("trackRevisions")
  end

  it "reads the val attribute (w:trackRevisions w:val=false)" do
    element = described_class.from_xml(
      '<w:trackRevisions xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" w:val="false"/>'
    )
    expect(element.value).to be(false)
  end
end

RSpec.describe "DocumentRoot track-changes API", type: :feature do
  let(:doc) { Uniword::Wordprocessingml::DocumentRoot.new }

  it "starts with tracking off" do
    expect(doc.track_changes_enabled?).to be(false)
  end

  it "turns on" do
    doc.track_changes_on!
    expect(doc.track_changes_enabled?).to be(true)
    expect(doc.settings.track_changes)
      .to be_a(Uniword::Wordprocessingml::TrackChanges)
  end

  it "turns off after being on" do
    doc.track_changes_on!
    doc.track_changes_off!
    expect(doc.track_changes_enabled?).to be(false)
    expect(doc.settings.track_changes).to be_nil
  end

  it "creates settings on demand when turning on" do
    expect(doc.settings).to be_nil
    doc.track_changes_on!
    expect(doc.settings).to be_a(Uniword::Wordprocessingml::Settings)
  end

  it "emits trackRevisions in settings XML" do
    doc.track_changes_on!
    settings_xml = doc.settings.to_xml
    expect(settings_xml).to include("trackRevisions")
  end
end
