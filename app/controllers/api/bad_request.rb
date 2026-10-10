module Api
  # A request the API can't act on as sent (bad amount, bad date). Rendered as
  # a 400 by Api::V1::BaseController.
  class BadRequest < StandardError; end
end
