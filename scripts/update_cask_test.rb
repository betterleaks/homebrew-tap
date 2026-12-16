# frozen_string_literal: true

# Run with ruby scripts/update_cask_test.rb
require "minitest/autorun"
require_relative "update_cask"

class UpdateCaskTest < Minitest::Test
  def setup
    @v1 = BetterleaksCask.new("v1")
    @v2 = BetterleaksCask.new("v2")
    # Keep the starting versions fixed as the live casks advance.
    @legacy = File.read(File.expand_path("../Casks/betterleaks@1.rb", __dir__))
                  .sub(/^  version ".*"$/, '  version "1.10.0"')
    @stable = File.read(File.expand_path("../Casks/betterleaks.rb", __dir__))
                  .sub(/^  version ".*"$/, '  version "2.0.0"')
    @manifest = <<~SUMS
      #{"a" * 64}  betterleaks_2.0.2_darwin_arm64.tar.gz
      #{"b" * 64}  betterleaks_2.0.2_darwin_x64.tar.gz
      #{"c" * 64}  betterleaks_2.0.2_linux_arm64.tar.gz
      #{"d" * 64}  betterleaks_2.0.2_linux_x64.tar.gz
      #{"e" * 64}  betterleaks_2.0.2_windows_x64.zip
    SUMS
    @legacy_manifest = @manifest.gsub("2.0.2", "1.10.1")
  end

  def test_release_lines_bind_the_cask_to_the_upstream_branch
    assert_equal ["Casks/betterleaks@1.rb", "v1.x"], [@v1.path, @v1.branch]
    assert_equal ["Casks/betterleaks.rb", "main"], [@v2.path, @v2.branch]
    assert_raises(KeyError) { BetterleaksCask.new("v3") }
  end

  def test_automatic_selection_is_numeric_and_strictly_newer_within_each_line
    tags = %w[v1.10.1 v1.9.9 v1.11.0-rc.1 v2.10.1 v2.10.10 v2.10.9 v2.11.0-rc.1 v3.0.0 v2.012.0 v2.9.9]
    assert_equal "v1.10.1", @v1.select_tag(@legacy, "", tags)
    assert_equal "v2.10.10", @v2.select_tag(@stable, "", tags)
    assert_nil @v1.select_tag(@legacy, "", %w[v1.10.0 v1.9.9 v2.0.2])
    assert_nil @v2.select_tag(@stable, "", %w[v1.10.1 v2.0.0-rc.23])
    current = @stable.sub("2.0.0", "2.10.10")
    assert_nil @v2.select_tag(current, "", tags)
    assert_nil @v2.select_tag(current, "", ["v2.9.9"])
  end

  def test_explicit_tag_only_updates_its_own_line_and_can_repair_the_current_release
    assert_equal "v1.10.1", @v1.select_tag(@legacy, "v1.10.1", [])
    assert_equal "v2.0.2", @v2.select_tag(@stable, "v2.0.2", [])
    assert_nil @v2.select_tag(@stable, "v1.10.1", ["v2.0.2"])
    assert_nil @v1.select_tag(@legacy, "v2.0.2", ["v1.10.1"])
    assert_equal "v1.10.0", @v1.select_tag(@legacy, "v1.10.0", [])
    assert_equal "v2.0.0", @v2.select_tag(@stable, "v2.0.0", [])
  end

  def test_rejects_downgrades_and_malformed_or_unsupported_requests
    assert_raises(RuntimeError) { @v1.select_tag(@legacy, "v1.9.9", []) }
    assert_raises(RuntimeError) { @v2.select_tag(@stable.sub("2.0.0", "2.0.2"), "v2.0.1", []) }
    %W[v1.10.1-rc.1 v2.0.3-rc.1 v2.01.0 v2.0.03 v3.0.0 2.0.3 v2.0.3\n].each do |tag|
      assert_raises(RuntimeError) { @v1.select_tag(@legacy, tag, []) }
      assert_raises(RuntimeError) { @v2.select_tag(@stable, tag, []) }
    end
  end

  def test_requires_one_valid_digest_per_exact_archive
    first = @manifest.lines.first
    [@manifest + first, @manifest.sub(first, ""), @manifest.sub(".tar.gz", ".tar.gz.sig"),
     @manifest.sub("a", "A"), @manifest.sub("a", ""), @manifest.sub("a", "aa"),
     @manifest + first.sub("a", "z")].each do |manifest|
      assert_raises(RuntimeError) { @v2.checksums(manifest, "2.0.2") }
    end
  end

  def test_render_rejects_cross_line_tags_casks_and_checksums
    assert_raises(RuntimeError) { @v1.render(@legacy, "v2.0.2", @manifest) }
    assert_raises(RuntimeError) { @v2.render(@stable, "v1.10.1", @legacy_manifest) }
    assert_raises(RuntimeError) { @v2.render(@legacy, "v2.0.2", @manifest) }
    assert_raises(RuntimeError) { @v1.render(@legacy, "v1.10.1", @manifest) }
  end

  def test_render_changes_only_version_and_corresponding_hashes_in_each_layout
    # The v1 and v2 casks list architectures in opposite orders.
    [
      [@v1, @legacy, "1.10.1", @legacy_manifest, %w[a b c d]],
      [@v2, @stable, "2.0.2", @manifest, %w[b a d c]]
    ].each do |updater, cask, version, manifest, digests|
      expected = cask.sub(/^  version ".*"$/, %(  version "#{version}"))
                     .gsub(/sha256 ".*"/) { %(sha256 "#{digests.shift * 64}") }
      tag = "v#{version}"
      result = updater.render(cask, tag, manifest)
      assert_equal expected, result
      assert_equal result, updater.render(result, tag, manifest)
      assert_equal result, updater.render(result.sub("b" * 64, "0" * 64), tag, manifest)
      assert_raises(RuntimeError) do
        updater.render(cask.sub("linux_arm64", "linux_x64"), tag, manifest)
      end
    end
  end
end
