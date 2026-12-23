class HomeController < ApplicationController
  def index
    today = Time.current.in_time_zone("America/Santiago").to_date
    plantas = trabajos_summary_plantas
    @trabajos_report = TrabajosReport.new(today: today, plantas: plantas) if plantas.any? && turbo_frame_request_id != "task-results"
    @query = params[:q].to_s.strip
    tasks = Task.assigned_to(current_user[:email]).matching(@query).includes(:items).ordered.to_a
    @result_count = tasks.size
    pending = tasks.reject { |task| task.status == "done" }
    @group_by = %w[category plant status date].include?(params[:group_by]) ? params[:group_by] : "category"
    @task_groups = case @group_by
    when "category" then Task::CATEGORIES.to_h { |value, label| [ label, pending.select { |task| task.category == value } ] }
    when "plant" then Task::PLANTS.to_h { |value| [ value, pending.select { |task| task.plant == value } ] }
    when "status" then Task::STATUSES.to_h { |value, label| [ label, tasks.select { |task| task.status == value } ] }
    else
      {
        "Hoy · incluye vencidas" => pending.select { |task| task.due_on && task.due_on <= today },
        "Esta semana" => pending.select { |task| task.due_on && task.due_on > today && task.due_on <= today.end_of_week },
        "Más tarde" => pending.select { |task| task.due_on.nil? || task.due_on > today.end_of_week }
      }
    end
    @completed_tasks = tasks.select { |task| task.status == "done" }
  end
end
