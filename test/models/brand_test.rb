require "test_helper"

# Brand (emails) and tokens.css (the app) must name the same colours.
class BrandTest < ActiveSupport::TestCase
  TOKENS_CSS = Rails.root.join("app/assets/stylesheets/tokens.css").read

  def css_value(name)
    # the first declaration in :root, e.g.  --bg: light-dark(#F6F8FB, #0A0F17);
    TOKENS_CSS[/^\s*--#{Regexp.escape(name)}:\s*([^;]+);/, 1]&.strip or flunk "--#{name} is missing from tokens.css"
  end

  test "every Brand token matches tokens.css in light and dark" do
    Brand::TOKENS.each do |name, (light, dark)|
      value = css_value(name)
      if dark
        assert_equal "light-dark(#{light}, #{dark})", value, "--#{name}"
      else
        assert_match(/\Alight-dark\(#{Regexp.escape(light)},/, value, "--#{name}")
      end
    end
  end

  test "the solid dark lines are the translucent tokens over the dark surface" do
    assert_match(/rgb\(255 255 255 \/ \.09\)/, css_value("line"))
    assert_match(/rgb\(255 255 255 \/ \.36\)/, css_value("line-strong"))
    surface = Brand.dark("surface").delete("#").scan(/../).map { |c| c.to_i(16) }
    { "line" => 0.09, "line-strong" => 0.36 }.each do |name, alpha|
      expected = "#" + surface.map { |c| (c + (255 - c) * alpha).round.to_s(16).rjust(2, "0").upcase }.join
      assert_equal expected, Brand::SOLID_DARK[name], name
    end
  end

  test "email colours come from Brand" do
    assert_equal Brand.light("accent"), EmailHelper::C[:accent]
    assert_equal Brand.light("text"), EmailHelper::C[:ink]
    assert_equal Brand.light("bg"), EmailHelper::C[:bg]
    assert_equal Brand.dark("surface"), EmailHelper::DARK[:card]
  end

  test "soft tints mix in oklab like color-mix" do
    assert_equal "#FFFFFF", Brand.mix_oklab("#FFFFFF", "#000000", 1.0)
    soft = Brand.soft("pos")
    assert_not_equal Brand.light("pos"), soft
    assert_operator soft.delete("#").to_i(16), :>, Brand.light("pos").delete("#").to_i(16)
  end
end
