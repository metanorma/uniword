# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# Self-cleaning temporary directory for specs that save documents.
#
# Windows AV scanners and the search indexer hold freshly-written files
# for a while after the write. Dir.mktmpdir's own cleanup unlinks the
# tree without waiting, so a spec whose assertions all passed still
# fails with Errno::EACCES when the block ends. This helper owns the
# cleanup: it waits the lock out, and on Windows gives up without
# failing (mirroring ZipPackager#remove_temp_file) — everywhere else
# it behaves exactly like Dir.mktmpdir.
module TmpdirHelpers
  REMOVE_ATTEMPTS = 60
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
    rescue Errno::EACCES => e
      raise unless Gem.win_platform?

      attempts -= 1
      if attempts.positive?
        sleep(REMOVE_WAIT)
        retry
      end

      # Best-effort on Windows, mirroring ZipPackager#remove_temp_file:
      # the scanner can hold a fresh archive for minutes. Leaving the
      # directory for the runner to discard beats failing an example
      # whose assertions already passed.
      warn "with_tmpdir: could not remove #{dir} after " \
           "#{REMOVE_ATTEMPTS} attempts (#{e.class})"
    end
  end
end

RSpec.configure { |config| config.include TmpdirHelpers }
