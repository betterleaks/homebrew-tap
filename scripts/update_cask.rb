# frozen_string_literal: true

class BetterleaksCask
  TARGETS = {
    "v1" => { path: "Casks/betterleaks@1.rb", branch: "v1.x" },
    "v2" => { path: "Casks/betterleaks.rb", branch: "main" }
  }.freeze
  TAG = /\A(v[12])\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z/
  VERSION = /^  version "(\d+\.\d+\.\d+)"$/
  PLATFORMS = %w[darwin_x64 darwin_arm64 linux_x64 linux_arm64].freeze
  URL_PREFIX = 'https://github.com/betterleaks/betterleaks/releases/download/v#{version}/betterleaks_#{version}_'

  attr_reader :path, :branch

  def initialize(line)
    target = TARGETS.fetch(line)
    @line = line
    @path = target.fetch(:path)
    @branch = target.fetch(:branch)
  end

  def current_version(cask)
    versions = cask.scan(VERSION)
    raise "Expected one cask version" unless versions.size == 1

    version = Gem::Version.new(versions.first.first)
    raise "Expected a #{@line} cask" unless "v#{version.segments.first}" == @line

    version
  end

  def validate_tag(cask, tag)
    raise "Expected a stable #{@line}.x.y tag" unless tag[TAG, 1] == @line
    raise "Refusing to downgrade" if Gem::Version.new(tag[1..]) < current_version(cask)

    tag
  end

  def select_tag(cask, requested, published)
    # An exact dispatch runs both jobs. Only the matching line may repair or upgrade its cask.
    unless requested.empty?
      line = requested[TAG, 1]
      raise "Expected a stable v1.x.y or v2.x.y tag" unless line
      return unless line == @line

      return validate_tag(cask, requested)
    end

    candidates = published.select { |tag| tag[TAG, 1] == @line }
    latest = candidates.map { |tag| Gem::Version.new(tag[1..]) }.max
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
  updater = BetterleaksCask.new(ENV.fetch("RELEASE_LINE", "v2"))
  cask = File.read(updater.path)
  case ARGV.first
  when "select"
    tag = updater.select_tag(cask, ENV.fetch("REQUESTED_TAG", ""), $stdin.readlines(chomp: true))
    if tag
      puts "tag=#{tag}", "branch=#{updater.branch}", "cask=#{updater.path}"
    else
      warn "No update for #{updater.path}"
    end
  when "render"
    updated = updater.render(cask, ARGV.fetch(1), File.read(ARGV.fetch(2)))
    File.write(updater.path, updated) unless updated == cask
  else
    abort "Usage: update_cask.rb select | render TAG CHECKSUMS"
  end
end
