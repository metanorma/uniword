# frozen_string_literal: true

require "spec_helper"
require "logger"
require "stringio"

# Reports a worker Ractor's outcome to its port: [:ok, value] or
# [:error, class, message].
module RactorSpecHelper
  def self.report(port)
    port.send([:ok, yield])
  rescue Exception => e # rubocop:disable Lint/RescueException
    port.send([:error, e.class.name, e.message])
  end
end

RSpec.describe Uniword::Context do
  after do
    # Do not leak a bound Context between examples
    described_class.current = described_class.new
  end

  describe ".current" do
    it "is the Context bound to the calling Ractor" do
      context = described_class.new
      described_class.current = context
      expect(described_class.current).to be(context)
    end

    it "builds a default Context once when none is bound" do
      described_class.current = nil
      first = described_class.current
      expect(first.configuration.validate_on_save).to be(true)
      expect(described_class.current).to be(first)
    end
  end

  describe "Uniword configuration" do
    it "is the configuration of the current Context" do
      Uniword.configure { |config| config.xsd_validation = true }
      expect(Uniword.configuration.xsd_validation).to be(true)
      expect(described_class.current.configuration.xsd_validation).to be(true)
    end
  end

  describe "Uniword logger" do
    it "is the logger of the current Context" do
      custom = Logger.new(StringIO.new)
      Uniword::Logger.logger = custom
      expect(Uniword::Logger.logger).to be(custom)
      expect(described_class.current.logger).to be(custom)
    end
  end

  # The Ractor worker path of metanorma targets Ruby 4.
  next unless defined?(Ractor) &&
    Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("4.0")

  def worker_result(port)
    result = port.receive
    unless result.first == :ok
      raise "worker failed: #{result[1]}: #{result[2]}"
    end

    result[1]
  end

  it "gives a worker the configuration and registries handed to it" do
    Uniword.configure { |config| config.xsd_validation = true }
    Uniword::Plugin::Registry.register_cli_command(:context_spec, Class.new)
    configuration = Uniword.configuration
    registries = described_class.current.registries
    port = Ractor::Port.new
    Ractor.new(port, described_class, configuration, registries) do |p, ctx, config, regs|
      RactorSpecHelper.report(p) do
        ctx.current = ctx.new(configuration: config, registries: regs)
        [Uniword.configuration.xsd_validation,
         Uniword::Plugin::Registry.cli_commands[:context_spec].is_a?(Class)]
      end
    end
    expect(worker_result(port)).to eq([true, true])
    expect(Uniword::Plugin::Registry.cli_commands[:context_spec]).to be_a(Class)
    Uniword::Plugin::Registry.cli_commands.delete(:context_spec)
  end

  it "seeds a worker with the global read-only built-ins" do
    port = Ractor::Port.new
    Ractor.new(port) do |p|
      RactorSpecHelper.report(p) do
        [Uniword::Docx::PartLoader.loader_for(:xml_model).class.name,
         Uniword::Ooxml::PartRegistry.find_by_key(:styles).part_name,
         Uniword::Resource::ThemeMappingLoader.mapping["themes"].is_a?(Hash),
         Uniword::Resource::FontSubstitutor.registry.is_a?(Hash),
         [true, false].include?(Uniword::Mhtml::MathConverter.plurimath_available?)]
      end
    end
    loader, styles, themes, fonts, plurimath = worker_result(port)
    expect(loader).to eq("Uniword::Docx::PartLoader::XmlModelLoader")
    expect(styles).to eq("/word/styles.xml")
    expect(themes).to be(true)
    expect(fonts).to be(true)
    expect(plurimath).to be(true)
  end

  it "keeps each Ractor's registrations separate" do
    element_class = Class.new(Uniword::Wordprocessingml::Paragraph)
    stub_const("ContextSpecParagraph", element_class)
    Uniword::ElementRegistry.register(ContextSpecParagraph)
    expect(Uniword::ElementRegistry.count).to be_positive
    port = Ractor::Port.new
    Ractor.new(port) do |p|
      RactorSpecHelper.report(p) do
        Uniword::ElementRegistry.count
      end
    end
    expect(worker_result(port)).to eq(0)
  end
end
