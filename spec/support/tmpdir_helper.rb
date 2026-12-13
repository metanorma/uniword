# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# Self-cleaning temporary directory for specs that save documents.
#
# Windows AV scanners and the search indexer hold freshly-written files
# for a while after the write. Dir.mktmpdir's own cleanup unlinks the
# tree without waiting, so a spec whose assertions all passed still
# fails with Errno::EACCES when the block ends. This helper owns the
# cleanup so it can wait the lock out; everywhere else it behaves
# exactly like Dir.mktmpdir.
module TmpdirHelpers
  REMOVE_ATTEMPTS = 10
  REMOVE_WAIT = 0.5

  def with_tmpdir
    dir = Dir.mktmpdir
    begin
      yield dir
    ensure
      TmpdirHelpers.remove_entry_retried(dir)
    end
  end

  def self.remove_entry_retried(dir)
    attempts = REMOVE_ATTEMPTS
    begin
      FileUtils.remove_entry(dir)
    rescue Errno::EACCES
      raise unless Gem.win_platform?

      attempts -= 1
      raise unless attempts.positive?

      sleep(REMOVE_WAIT)
      retry
    end
  end
end

RSpec.configure { |config| config.include TmpdirHelpers }
