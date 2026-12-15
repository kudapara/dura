# /styleguide: every token and component of the Dura design system, in every
# state, on the live stylesheets. For people building Dura, not for search:
# signed-in only, noindex, and no household data (the samples are made up).
# It is on in production too: it shows nothing private, and designers and
# engineers check the live build against it.
class StyleguidesController < ApplicationController
  def show
    response.set_header("X-Robots-Tag", "noindex, nofollow")
  end
end
