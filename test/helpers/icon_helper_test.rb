require "test_helper"

class IconHelperTest < ActionView::TestCase
  test "every vendored icon is a real SVG" do
    Dir[Rails.root.join("app/assets/images/icons/*.svg")].each do |path|
      assert File.read(path).lstrip.start_with?("<svg"), "#{File.basename(path)} is not an SVG"
    end
  end

  test "icon renders an aria-hidden svg" do
    assert_match(/\A<svg class="ico" width="1em" height="1em" aria-hidden="true"/, icon("check-circle"))
  end
end
