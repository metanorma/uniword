# frozen_string_literal: true

require "spec_helper"
require "open3"

# The builder generation specs write .docx files under spec/uniword/tmp/.
# Those files are spec output and must never end up in the repository.
RSpec.describe "Generated spec output" do
  let(:root) { File.expand_path("../..", __dir__) }
  let(:output_dir) { "spec/uniword/tmp" }

  def git(*args)
    Open3.capture2("git", "-C", root, *args)
  end

  before do
    _out, status = git("rev-parse", "--is-inside-work-tree")
    skip "not a git checkout" unless status.success?
  end

  it "is ignored by git" do
    _out, status = git("check-ignore", "-q", "--no-index",
                       "#{output_dir}/generated_docs/example.docx")

    expect(status.success?).to be(true)
  end

  it "has no tracked files" do
    tracked, _status = git("ls-files", "--", output_dir)

    expect(tracked.lines).to be_empty
  end
end
