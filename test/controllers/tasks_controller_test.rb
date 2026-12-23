require "test_helper"

class TasksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @task = Task.create!(title: "Inspeccionar equipo", assignee_emails: [ "usuario@msindustrial.cl" ], creator_email: "jose.jerez@msindustrial.cl", due_on: Time.current.in_time_zone("America/Santiago").to_date)
  end

  test "board searches across completed tasks, checklist and comments with filters" do
    sign_in_with_google(email: @task.creator_email)
    @task.update!(status: "done", description: "Inspección al 90%")
    @task.items.create!(title: "Medir presión", due_on: Date.current)
    @task.comments.create!(body: "Revisar válvula", author_email: @task.creator_email)
    @task.update!(status: "done")
    [ "equipo", "INSPECCION", "presion", "válvula", "usuario@", "%" ].each do |query|
      get tasks_path, params: { q: query, group_by: "plant" }
      assert_response :success
      assert_select "article a.stretched-link[href=?]", task_path(@task), count: 1
      assert_select "input[type=search][name=q]"
      assert_select "a", text: "Limpiar"
    end
    get tasks_path, params: { q: "válvula", assignee: "otro@msindustrial.cl" }
    assert_select "article", count: 0
    assert_select "p", text: /Sin resultados/
  end

  test "my tasks opens matching completed tasks and never searches another users comments" do
    sign_in_with_google(email: @task.assignee_emails.first)
    @task.update!(status: "done")
    other = @task.dup
    other.update!(title: "Privada", assignee_emails: [ "otro@msindustrial.cl" ])
    other.comments.create!(body: "equipo", author_email: @task.creator_email)
    get root_path, params: { q: "equipo" }
    assert_response :success
    assert_select "details[open] article a[href=?]", task_path(@task)
    assert_select "article a[href=?]", task_path(other), count: 0
    assert_select "p", text: /1 tarea para/
  end

  test "anonymous users must authenticate" do
    get tasks_path
    assert_redirected_to login_path
  end

  test "both admins can create and edit tasks" do
    %w[jose.jerez@msindustrial.cl fernando.gonzalez@msindustrial.cl].each do |email|
      sign_in_with_google(email: email)
      get tasks_path
      assert_response :success
      get new_task_path
      assert_response :success
      assert_select "input[type=checkbox][name=?][value=?]", "task[assignee_emails][]", email
      assert_select "input[type=email]", count: 0
      assert_difference("Task.count") do
        post tasks_path, params: { task: { title: "Revisar", assignee_email: " Otro@msindustrial.cl ", creator_email: "fake", priority: "high" } }
      end
      assert_equal email, Task.last.creator_email
      assert_equal [ "otro@msindustrial.cl" ], Task.last.assignee_emails
      get edit_task_path(@task)
      assert_response :success
    end
  end

  test "Fernando can open another user's card from the board and comment" do
    admin = "fernando.gonzalez@msindustrial.cl"
    sign_in_with_google(email: admin)

    %w[status plant category].each do |group|
      get tasks_path, params: { group_by: group, assignee: @task.assignee_emails.first }
      assert_select "article a.stretched-link[href=?]", task_path(@task), count: 1
      assert_select "article a.position-relative.z-2[href=?]", edit_task_path(@task)
      assert_select "article[draggable=true] a.stretched-link[draggable=false]" if group == "status"
    end

    get task_path(@task)
    assert_select "form[action=?] textarea", task_comments_path(@task)
    post task_comments_path(@task), params: { task_comment: { body: "¿Cómo va la inspección?" } }
    assert_response :see_other
    assert_equal admin, @task.comments.sole.author_email
    follow_redirect!
    assert_select "ol li", text: /¿Cómo va la inspección\?/
  end

  test "a shared task appears once per assignee and access follows assignment edits" do
    admin = "jose.jerez@msindustrial.cl"
    first = "usuario@msindustrial.cl"
    second = "otra@msindustrial.cl"
    sign_in_with_google(email: admin)
    post tasks_path, params: { task: { title: "Tarea compartida", assignee_emails: [ "", first, " OTRA@msindustrial.cl ", second ] } }
    assert_redirected_to tasks_path
    task = Task.last
    assert_equal [ first, second ], task.assignee_emails

    get edit_task_path(task)
    assert_select "input[type=checkbox][name=?][checked]", "task[assignee_emails][]", count: 2
    get tasks_path, params: { assignee: second }
    assert_select "select[name=assignee] option[value=?]", second
    assert_select "article a[href=?]", task_path(task), count: 1
    assert_select "article a[href=?]", task_path(@task), count: 0

    [ first, second ].each do |email|
      sign_in_with_google(email: email)
      get root_path
      assert_select "article a[href=?]", task_path(task), count: 1
      get task_path(task)
      assert_response :success
      assert_select "article", text: /usuario@msindustrial\.cl, otra@msindustrial\.cl/
      post task_comments_path(task), params: { task_comment: { body: "Revisado por #{email}" } }
      assert_response :see_other
    end

    sign_in_with_google(email: admin)
    patch task_path(task), params: { task: { assignee_emails: [ "" ] } }
    assert_response :unprocessable_entity
    assert_equal [ first, second ], task.reload.assignee_emails
    patch task_path(task), params: { task: { assignee_emails: [ second ] } }
    assert_redirected_to tasks_path
    assert_equal [ second ], task.reload.assignee_emails

    sign_in_with_google(email: first)
    get task_path(task)
    assert_response :not_found
    post task_comments_path(task), params: { task_comment: { body: "Fuera de la asignación" } }
    assert_response :not_found
  end

  test "regular users cannot administer or change other users tasks" do
    sign_in_with_google
    get tasks_path
    assert_response :forbidden
    get new_task_path
    assert_response :forbidden
    get edit_task_path(@task)
    assert_response :forbidden
    assert_no_difference("Task.count") { post tasks_path, params: { task: { title: "Forbidden" } } }
    assert_response :forbidden
    other = Task.create!(title: "Privada", assignee_emails: [ "otro@msindustrial.cl" ], creator_email: "jose.jerez@msindustrial.cl")
    patch task_path(other), params: { task: { status: "done" } }
    assert_response :forbidden
    assert_equal "pending", other.reload.status
    patch task_path(@task), params: { task: { status: "done", title: "Changed", assignee_emails: [ "otro@msindustrial.cl" ] } }
    assert_response :forbidden
    assert_equal "pending", @task.reload.status
    assert_equal "Inspeccionar equipo", @task.title
    assert_equal [ "usuario@msindustrial.cl" ], @task.assignee_emails
  end

  test "home groups only own tasks by Chilean dates" do
    travel_to Time.utc(2026, 11, 4, 15) do
      @task.update!(due_on: Date.new(2026, 11, 3))
      [ [ "Semana", Date.new(2026, 11, 8) ], [ "Futura", Date.new(2026, 11, 9) ], [ "Sin fecha", nil ] ].each do |title, date|
        Task.create!(title: title, due_on: date, assignee_emails: @task.assignee_emails, creator_email: @task.creator_email)
      end
      Task.create!(title: "Invisible", assignee_emails: [ "otro@msindustrial.cl" ], creator_email: @task.creator_email)
      sign_in_with_google
      get root_path, params: { group_by: "date" }
      assert_response :success
      assert_select "section", count: 3
      assert_select "section:nth-child(1)", text: /Inspeccionar equipo/
      assert_select "section:nth-child(2)", text: /Semana/
      assert_select "section:nth-child(3)", text: /Futura.*Sin fecha/m
      assert_select "article", count: 4
      assert_select "a[href=?]", tasks_path, count: 0
    end
  end

  test "board supports dragging and saves status via JSON" do
    sign_in_with_google(email: "jose.jerez@msindustrial.cl")
    get tasks_path
    assert_select "section[data-task-status]", count: 3
    assert_select "article[draggable=true]", count: 1
    patch task_path(@task), params: { task: { status: "in_progress" } }, as: :json
    assert_response :success
    assert_equal "in_progress", @task.reload.status
    patch task_path(@task), params: { task: { status: "invalid" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal "in_progress", @task.reload.status
  end

  test "checklist updates are scoped and progress is computed" do
    item = @task.items.create!(title: "Paso", due_on: Date.current)
    other = Task.create!(title: "Otra", assignee_emails: [ "otro@msindustrial.cl" ], creator_email: @task.creator_email)
    foreign_item = other.items.create!(title: "Privado", due_on: Date.current)
    sign_in_with_google(email: "fernando.gonzalez@msindustrial.cl")
    patch task_path(@task), params: { task: { items_attributes: [ { id: item.id, completed: true } ] } }, as: :json
    assert_response :success
    assert_equal 100, response.parsed_body["completion_percentage"]
    assert_equal "done", @task.reload.status
    assert_equal "Paso", item.reload.title
    assert item.completed?
    patch task_path(@task), params: { task: { items_attributes: [ { id: foreign_item.id, completed: true } ] } }, as: :json
    assert_response :not_found
    assert_not foreign_item.reload.completed?
    sign_in_with_google
    get task_path(other)
    assert_response :not_found
    get task_path(@task)
    assert_response :success
    assert_select "input[type=checkbox][checked]", count: 1
  end

  test "completed cards replace urgency with a green badge and keep the full detail accessible" do
    sign_in_with_google(email: @task.creator_email)
    @task.update!(status: "done", priority: "urgent", description: "Detalle de cierre")
    get tasks_path
    assert_select "article[draggable=true] .card-body.py-2" do
      assert_select ".badge.text-bg-success", text: "Terminado"
      assert_select ".text-bg-danger", count: 0
      assert_select "a.stretched-link[href=?]", task_path(@task), text: @task.title
    end
    assert_not_includes response.body, "Detalle de cierre"
    get task_path(@task)
    assert_select "article", text: /Detalle de cierre/
    assert_select "a[href=?]", edit_task_path(@task)
    @task.update!(status: "in_progress")
    get tasks_path
    assert_select "article .badge.text-bg-danger", text: "Urgente"
  end

  test "grouping by class puts completed tasks last while preserving due date order" do
    sign_in_with_google(email: @task.creator_email)
    done = @task.dup
    done.update!(title: "Terminada", status: "done", due_on: @task.due_on.yesterday)
    active = @task.dup
    active.update!(title: "En curso", status: "in_progress", due_on: @task.due_on.tomorrow)

    get tasks_path, params: { group_by: "category", assignee: @task.assignee_emails.first }
    assert_response :success
    assert_equal [ @task, active, done ].map { |task| task_path(task) },
                 css_select("article a.stretched-link").map { |link| link["href"] }
  end

  test "board groups by plant and category without enabling status dragging" do
    sign_in_with_google(email: "jose.jerez@msindustrial.cl")
    %w[plant category].each do |group|
      get tasks_path, params: { group_by: group }
      assert_response :success
      assert_select "section", count: group == "plant" ? 4 : 3
      assert_select "article[draggable]", count: 0
    end
  end

  test "dynamically added checklist rows persist through create and edit" do
    sign_in_with_google(email: "jose.jerez@msindustrial.cl")
    get new_task_path
    template = Nokogiri::HTML(response.body).at_css('template[data-task-items-target="template"]')
    rows = {}
    [ "123e4567-e89b-12d3-a456-426614174000", "123e4567-e89b-12d3-a456-426614174001" ].each_with_index do |index, number|
      template.css("input[name]").each do |input|
        name = input["name"].gsub("NEW_ITEM", index)
        rows[name] = case name
        when /\[title\]$/ then "Paso #{number + 1}"
        when /\[due_on\]$/ then "2026-11-10"
        else input["value"]
        end
      end
    end
    params = Rack::Utils.parse_nested_query(URI.encode_www_form(rows))
    params["task"].merge!("title" => "Con checklist", "assignee_email" => "usuario@msindustrial.cl")
    assert_difference("TaskItem.count", 2) { post tasks_path, params: params }
    assert_redirected_to tasks_path
    task = Task.order(:id).last
    assert_equal [ "Paso 1", "Paso 2" ], task.items.order(:id).pluck(:title)
    patch task_path(task), params: { task: { items_attributes: { "1730000000002" => { title: "Paso 3", due_on: "2026-11-11" } } } }
    assert_redirected_to tasks_path
    assert_equal 3, task.items.reload.size
  end

  test "checklist closes only when every step is checked and reopens when unchecked" do
    first = @task.items.create!(title: "Uno", due_on: Date.current)
    second = @task.items.create!(title: "Dos", due_on: Date.current)
    sign_in_with_google(email: "fernando.gonzalez@msindustrial.cl")
    patch task_path(@task), params: { task: { items_attributes: [ { id: first.id, completed: true } ] } }, as: :json
    assert_equal "pending", @task.reload.status
    assert_equal 50, response.parsed_body["completion_percentage"]
    patch task_path(@task), params: { task: { items_attributes: [ { id: second.id, completed: true } ] } }, as: :json
    assert_equal "done", @task.reload.status
    patch task_path(@task), params: { task: { items_attributes: [ { id: first.id, completed: false } ] } }, as: :json
    assert_equal "in_progress", @task.reload.status
    assert_equal 50, response.parsed_body["completion_percentage"]
  end

  test "personal board defaults to class and offers other groupings without exposing other users" do
    @task.update!(category: "safety", plant: "LCA")
    Task.create!(title: "Invisible", assignee_emails: [ "otro@msindustrial.cl" ], creator_email: @task.creator_email)
    sign_in_with_google
    get root_path
    assert_select "select[name=group_by] option[selected][value=category]"
    assert_select "section", count: 3
    assert_select "section:first-child", text: /Seguridad.*Inspeccionar equipo/m
    %w[plant status date].each do |group|
      get root_path, params: { group_by: group }
      assert_response :success
      assert_select "select[name=group_by] option[selected][value=?]", group
      assert_select "article", count: 1
      assert_select "article", text: /Invisible/, count: 0
    end
  end

  test "assignee sees disabled checklist and cannot mutate even using direct requests" do
    item = @task.items.create!(title: "Solo lectura", due_on: Date.current)
    sign_in_with_google
    [ root_path, task_path(@task) ].each do |path|
      get path
      assert_response :success
      assert_select "input[type=checkbox][disabled]", count: 1
      assert_select "a[href=?]", edit_task_path(@task), count: 0
      assert_select "[draggable=true]", count: 0
      assert_select "[data-controller=task-checklist]", count: 0
    end
    patch task_path(@task), params: { task: { status: "done", items_attributes: [ { id: item.id, completed: true } ] } }, as: :json
    assert_response :forbidden
    assert_not item.reload.completed?
    assert_equal "pending", @task.reload.status
    %w[jose.jerez@msindustrial.cl fernando.gonzalez@msindustrial.cl].each do |email|
      sign_in_with_google(email: email)
      get task_path(@task)
      assert_select "input[type=checkbox]:not([disabled])", count: 1
      assert_select "a[href=?]", edit_task_path(@task), count: 1
      patch task_path(@task), params: { task: { items_attributes: [ { id: item.id, completed: true } ] } }, as: :json
      assert_response :success
      assert item.reload.completed?
      item.update!(completed: false)
    end
  end

  test "invalid tasks render errors" do
    sign_in_with_google(email: "jose.jerez@msindustrial.cl")
    assert_no_difference("Task.count") do
      post tasks_path, params: { task: { title: "", assignee_emails: [ "external@example.com" ], status: "unknown" } }
    end
    assert_response :unprocessable_entity
  end
end
