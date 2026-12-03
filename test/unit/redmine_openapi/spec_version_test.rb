require 'minitest/autorun'
require File.expand_path('../../../lib/redmine_openapi/spec_version', __dir__)

class RedmineOpenapiSpecVersionTest < Minitest::Test
  Version = RedmineOpenapi::SpecVersion

  def test_supported_versions
    assert_equal %w[3.0.3 3.1.0 3.2.0], Version::ALL
  end

  def test_default
    assert_equal '3.1.0', Version::DEFAULT
  end

  def test_valid_predicate
    assert Version.valid?('3.0.3')
    assert Version.valid?('3.1.0')
    assert Version.valid?('3.2.0')
    assert Version.valid?(:'3.1.0')
    refute Version.valid?('3.3.0')
    refute Version.valid?('')
    refute Version.valid?(nil)
  end

  def test_normalize_keeps_supported_versions
    Version::ALL.each { |version| assert_equal version, Version.normalize(version) }
  end

  def test_normalize_falls_back_to_default
    assert_equal '3.1.0', Version.normalize('9.9.9')
    assert_equal '3.1.0', Version.normalize(nil)
    assert_equal '3.1.0', Version.normalize('')
  end

  def test_token_for_each_version
    assert_equal '303', Version.token_for('3.0.3')
    assert_equal '310', Version.token_for('3.1.0')
    assert_equal '320', Version.token_for('3.2.0')
  end

  def test_token_falls_back_for_unknown_version
    assert_equal '310', Version.token_for('9.9.9')
    assert_equal '310', Version.token_for(nil)
  end

  def test_version_for_each_token
    assert_equal '3.0.3', Version.version_for('303')
    assert_equal '3.1.0', Version.version_for('310')
    assert_equal '3.2.0', Version.version_for('320')
    assert_equal '3.2.0', Version.version_for(:'320')
  end

  def test_version_falls_back_for_unknown_token
    assert_equal '3.1.0', Version.version_for('999')
    assert_equal '3.1.0', Version.version_for(nil)
    assert_equal '3.1.0', Version.version_for('3.1.0')
  end

  def test_tokens_round_trip
    Version::ALL.each do |version|
      assert_equal version, Version.version_for(Version.token_for(version))
    end
  end

  def test_tokens_never_contain_a_dot
    # A dot cannot appear in a Rails dynamic segment, so a token with a dot
    # would make the viewer URL unroutable.
    Version::TOKENS.each do |token, version|
      refute_includes token, '.', "token for #{version} must not contain a dot"
      refute_includes token, '/'
      refute_includes token, '?'
      assert token.each_char.all? { |char| char == '_' || ('a'..'z').cover?(char) || ('A'..'Z').cover?(char) || ('0'..'9').cover?(char) }
    end
  end

  def test_every_version_has_a_token
    Version::ALL.each { |version| assert Version::TOKENS.value?(version), "#{version} has no token" }
  end
end
