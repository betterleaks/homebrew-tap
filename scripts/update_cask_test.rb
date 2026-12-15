# frozen_string_literal: true

# Run with ruby scripts/update_cask_test.rb
require "minitest/autorun"
require_relative "update_cask"

class UpdateCaskTest < Minitest::Test
  def setup
    # Keep the starting version fixed as the live cask advances.
    @cask = File.read(File.expand_path("../Casks/betterleaks.rb", __dir__))
                .sub(/^  version ".*"$/, '  version "1.8.1"')
    @manifest = <<~SUMS
      #{"a" * 64}  betterleaks_2.0.2_darwin_arm64.tar.gz
      #{"b" * 64}  betterleaks_2.0.2_darwin_x64.tar.gz
      #{"c" * 64}  betterleaks_2.0.2_linux_arm64.tar.gz
      #{"d" * 64}  betterleaks_2.0.2_linux_x64.tar.gz
      #{"e" * 64}  betterleaks_2.0.2_windows_x64.zip
    SUMS
  end

  def test_automatic_selection_is_numeric_and_strictly_newer
    tags = %w[v2.10.1 v2.10.10 v2.10.9 v2.11.0-rc.1 v3.0.0 v2.012.0 v2.9.9]
    assert_equal "v2.10.10", BetterleaksCask.select_tag(@cask, "", tags)
    assert_nil BetterleaksCask.select_tag(@cask, "", %w[v1.10.1 v2.0.0-rc.23])
    current = @cask.sub("1.8.1", "2.10.10")
    assert_nil BetterleaksCask.select_tag(current, "", tags)
    assert_nil BetterleaksCask.select_tag(current, "", ["v2.9.9"])
  end

  def test_explicit_tag_can_be_absent_from_stable_list_but_cannot_downgrade
    assert_equal "v2.0.2", BetterleaksCask.select_tag(@cask, "v2.0.2", [])
    current = @cask.sub("1.8.1", "2.0.2")
    assert_equal "v2.0.2", BetterleaksCask.select_tag(current, "v2.0.2", [])
    %W[v2.0.1 v2.0.3-rc.1 v2.01.0 v2.0.03 v1.0.0 2.0.3 v2.0.3\n].each do |tag|
      assert_raises(RuntimeError) { BetterleaksCask.select_tag(current, tag, []) }
    end
  end

  def test_requires_one_valid_digest_per_exact_archive
    first = @manifest.lines.first
    [@manifest + first, @manifest.sub(first, ""), @manifest.sub(".tar.gz", ".tar.gz.sig"),
     @manifest.sub("a", "A"), @manifest.sub("a", ""), @manifest.sub("a", "aa"),
     @manifest + first.sub("a", "z")].each do |manifest|
      assert_raises(RuntimeError) { BetterleaksCask.checksums(manifest, "2.0.2") }
    end
  end

  def test_render_changes_only_version_and_corresponding_hashes
    digests = %w[b a d c]
    expected = @cask.sub('version "1.8.1"', 'version "2.0.2"')
                    .gsub(/sha256 ".*"/) { %(sha256 "#{digests.shift * 64}") }
    result = BetterleaksCask.render(@cask, "v2.0.2", @manifest)
    assert_equal expected, result
    assert_equal result, BetterleaksCask.render(result, "v2.0.2", @manifest)
    assert_equal result, BetterleaksCask.render(result.sub("b" * 64, "0" * 64), "v2.0.2", @manifest)
    assert_raises(RuntimeError) do
      BetterleaksCask.render(@cask.sub("linux_arm64", "linux_x64"), "v2.0.2", @manifest)
    end
  end
end
