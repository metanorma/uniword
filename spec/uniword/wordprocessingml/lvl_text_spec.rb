# frozen_string_literal: true

require "spec_helper"

RSpec.describe Uniword::Wordprocessingml::LvlText do
  let(:namespace) do
    "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  end

  def round_trip_attribute(attributes)
    xml = %(<w:lvlText xmlns:w="#{namespace}" #{attributes}/>)
    model = described_class.from_xml(xml)
    Nokogiri::XML(model.to_xml).at_xpath("/w:lvlText/@w:val",
                                       "w" => namespace)
  end

  it "preserves an explicitly empty numbering level text attribute" do
    attribute = round_trip_attribute('w:val=""')

    expect(attribute).not_to be_nil
    expect(attribute.value).to eq("")
  end

  it "preserves a nonempty numbering level text attribute" do
    expect(round_trip_attribute('w:val="%1.%2)"').value).to eq("%1.%2)")
  end

  it "does not invent an empty attribute when the value is absent" do
    expect(round_trip_attribute("")).to be_nil
  end
end
