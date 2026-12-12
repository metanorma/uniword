# frozen_string_literal: true

source "https://rubygems.org"

gemspec path: "."

# Standard library gems that will be removed from default in Ruby 4.0
gem "benchmark"

gem "benchmark-ips"
gem "benchmark-memory"
gem "canon"
gem "get_process_mem"
gem "nokogiri", "~> 1.19" # Moxml adapter for spec comparisons
gem "rake"
gem "rspec"
gem "rubocop"
gem "rubocop-performance"
gem "rubocop-rake"
gem "rubocop-rspec"
gem "ruby-prof"
gem "yard"

# moxml 0.5.167 regressed same_node? on Leptris::XML::Attr (c_ptr); fixed in 0.5.168.
gem "moxml", "~> 0.6.0"

# DEV-only: enables the math cross-format specs (plurimath_adapter_spec,
# math_equation_spec). Optional at runtime - PlurimathAdapter lazy-requires
# it; omml (gemspec) handles the OMML wire format, plurimath converts
# between math formats (OMML <-> LaTeX/MathML/AsciiMath).
gem "plurimath", "~> 0.11"


# leptris 1.9.386-1.9.390 reject r:embed on a:blip; fixed in 1.9.391 (leptris-ruby#569).
gem "leptris", "~> 1.9.468"

# Ceradoc bridge (issue #80): plain-text editing round trip. DEV-only --
# optional at runtime (lazy requires), never in the gemspec, so no
# dependency cycle with ceradoc-docx which depends on uniword.
# The coradoc gem line was renamed coradoc → coridoc → ceradoc
# (2026-11-25); the Ceradoc::Docx / Ceradoc::Markdown /
# Ceradoc::AsciiDoc namespaces are the renamed successors.
gem "ceradoc", "~> 3.0"
gem "ceradoc-adoc", "~> 2.0"
gem "ceradoc-docx", "~> 0.1.6"
gem "ceradoc-markdown", "~> 1.0.14"
