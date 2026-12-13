# frozen_string_literal: true

require "spec_helper"

RSpec.describe TmpdirHelpers do
  describe "#with_tmpdir" do
    it "yields an existing directory and removes it afterwards" do
      yielded = nil

      with_tmpdir do |dir|
        yielded = dir
        expect(Dir.exist?(dir)).to be(true)
      end

      expect(Dir.exist?(yielded)).to be(false)
    end
  end
end
