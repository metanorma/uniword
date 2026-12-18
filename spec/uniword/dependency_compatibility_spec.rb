# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Metanorma dependency compatibility", type: :feature do
  let(:gemspec) do
    Gem::Specification.load(File.expand_path("../../uniword.gemspec", __dir__))
  end
  let(:leptris) do
    gemspec.runtime_dependencies.find { |dependency| dependency.name == "leptris" }
  end

  it "accepts the Leptris 1.10 line required by Metanorma" do
    expect(leptris.requirement.satisfied_by?(Gem::Version.new("1.10.0")))
      .to be true
  end
end
