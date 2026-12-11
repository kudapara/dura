require "test_helper"

# Reminder settings over the API: the switch really turns off, and the amount
# in a push body is opt-in (a lock screen has bystanders).
class ReminderSettingsApiTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @token = Session.issue_token!(user: @kuda, name: "Kuda agent").token
  end

  def api(method, path, params: nil)
    send(method, "/api/v1#{path}", params: params, headers: { "Authorization" => "Bearer #{@token}" }, as: params && :json)
    response.parsed_body
  end

  test "read the settings, turn reminders off, and opt into amounts" do
    body = api(:get, "/reminder_settings")
    assert_response :success
    assert_equal true, body["data"]["enabled"]
    assert_equal false, body["data"]["show_amounts"]

    api(:patch, "/reminder_settings", params: { enabled: false, show_amounts: true })
    assert_response :success
    assert_equal false, response.parsed_body["data"]["enabled"]
    assert_equal true, response.parsed_body["data"]["show_amounts"]
    assert_not_nil @kuda.reload.bill_reminder_opted_out_at
    assert @kuda.bill_reminder_show_amounts

    api(:patch, "/reminder_settings", params: { enabled: true, show_amounts: false })
    assert_nil @kuda.reload.bill_reminder_opted_out_at
    assert_not @kuda.bill_reminder_show_amounts
  end
end
