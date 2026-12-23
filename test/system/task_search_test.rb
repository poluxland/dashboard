require "application_system_test_case"

class TaskSearchTest < ApplicationSystemTestCase
  test "typing filters both boards and clearing restores tasks without losing focus" do
    email = "jose.jerez@msindustrial.cl"
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "task-search",
      info: { email: email, name: "Usuario", email_verified: true },
      extra: { id_info: { "hd" => "msindustrial.cl", "email_verified" => true } }
    )
    %w[Revisar Limpiar].each do |title|
      Task.create!(title: title, assignee_emails: [ email ], creator_email: email)
    end
    visit "/auth/google_oauth2/callback"
    [ tasks_path, root_path ].each do |path|
      visit path
      assert_selector "#task-results article", count: 2
      fill_in "Buscar tareas", with: "revi"
      assert_selector "#task-results article", count: 1
      assert_selector "input[name=q]:focus"
      assert_current_path(/q=revi/)
      find("input[name=q]").send_keys("x")
      assert_text "Sin resultados"
      click_link "Limpiar", class: "btn"
      assert_selector "#task-results article", count: 2
      assert_selector "input[name=q]:focus"
    end
  ensure
    OmniAuth.config.mock_auth[:google_oauth2] = nil
  end
end
