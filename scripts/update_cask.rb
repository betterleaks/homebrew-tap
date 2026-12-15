# frozen_string_literal: true

module BetterleaksCask
  CASK = "Casks/betterleaks.rb"
  TAG = /\Av2\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z/
  VERSION = /^  version "(\d+\.\d+\.\d+)"$/
  PLATFORMS = %w[darwin_x64 darwin_arm64 linux_x64 linux_arm64].freeze
  URL_PREFIX = 'https://github.com/betterleaks/betterleaks/releases/download/v#{version}/betterleaks_#{version}_'

  module_function

  def current_version(cask)
    versions = cask.scan(VERSION)
    raise "Expected one cask version" unless versions.size == 1

    Gem::Version.new(versions.first.first)
  end

  def validate_tag(cask, tag)
    raise "Expected a stable v2.x.y tag" unless TAG.match?(tag)
    raise "Refusing to downgrade" if Gem::Version.new(tag[1..]) < current_version(cask)

    tag
  end

  def select_tag(cask, requested, published)
    # An explicit dispatch can also repair hashes for the current version.
    return validate_tag(cask, requested) unless requested.empty?

    latest = published.grep(TAG).map { |tag| Gem::Version.new(tag[1..]) }.max
    "v#{latest}" if latest && latest > current_version(cask)
  end

  def checksums(manifest, version)
    rows = manifest.lines.map(&:split)
    PLATFORMS.to_h do |platform|
      archive = "betterleaks_#{version}_#{platform}.tar.gz"
      matches = rows.select { |row| row.include?(archive) }
      raise "Expected one checksum for #{archive}" unless matches.size == 1

      digest, filename, extra = matches.first
      unless filename == archive && !extra && /\A[0-9a-f]{64}\z/.match?(digest)
        raise "Invalid checksum for #{archive}"
      end
      [platform, digest]
    end
  end

  def render(cask, tag, manifest)
    version = validate_tag(cask, tag)[1..]
    updated = cask.sub(VERSION, %(  version "#{version}"))
    # Bind each hash to the archive URL immediately following it, independent of stanza order.
    checksums(manifest, version).each do |platform, digest|
      url = "#{URL_PREFIX}#{platform}.tar.gz"
      pattern = /^      sha256 "[0-9a-f]{64}"(?=\n      url "#{Regexp.escape(url)}"$)/
      raise "Expected one sha256 for #{platform}" unless updated.scan(pattern).size == 1

      updated.sub!(pattern, %(      sha256 "#{digest}"))
    end
    updated
  end
end

if $PROGRAM_NAME == __FILE__
  cask = File.read(BetterleaksCask::CASK)
  case ARGV.first
  when "select"
    tag = BetterleaksCask.select_tag(cask, ENV.fetch("REQUESTED_TAG", ""), $stdin.readlines(chomp: true))
    puts "tag=#{tag}" if tag
    warn "No newer stable v2 release" unless tag
  when "render"
    updated = BetterleaksCask.render(cask, ARGV.fetch(1), File.read(ARGV.fetch(2)))
    File.write(BetterleaksCask::CASK, updated) unless updated == cask
  else
    abort "Usage: update_cask.rb select | render TAG CHECKSUMS"
  end
end
