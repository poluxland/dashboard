class TasksController < ApplicationController
  before_action :require_task_admin!, except: :show

  def index
    @group_by = %w[status plant category].include?(params[:group_by]) ? params[:group_by] : "status"
    @groups = { "status" => Task::STATUSES, "plant" => Task::PLANTS.index_with(&:itself), "category" => Task::CATEGORIES }.fetch(@group_by)
    @query = params[:q].to_s.strip
    @tasks = Task.matching(@query).includes(:items)
    @tasks = @tasks.order(Task.arel_table[:status].eq("done").asc) if @group_by == "category"
    @tasks = @tasks.ordered
    @tasks = @tasks.assigned_to(params[:assignee]) if params[:assignee].present?
    @assignees = Task.distinct.pluck(Arel.sql("unnest(assignee_emails)")).sort
  end

  def show
    @task = accessible_tasks.includes(:items).find(params[:id])
    @comment = TaskComment.new
  end

  def new
    @task = Task.new
  end

  def create
    @task = Task.new(task_params.merge(creator_email: current_user[:email]))
    if @task.save
      redirect_to tasks_path, notice: "Tarea creada."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @task = accessible_tasks.find(params[:id])
  end

  def update
    scope = accessible_tasks
    @task = scope.find(params[:id])
    attributes = task_params
    saved = @task.with_lock { @task.update(attributes) }
    if saved
      respond_to do |format|
        format.html { redirect_to(tasks_path, notice: "Tarea actualizada.") }
        format.json { render json: { status: @task.status, completion_percentage: @task.completion_percentage } }
      end
    elsif request.format.json?
      render json: { errors: @task.errors.full_messages }, status: :unprocessable_entity
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private

  def accessible_tasks
    task_admin? ? Task.all : Task.assigned_to(current_user[:email])
  end

  def require_task_admin!
    head :forbidden unless task_admin?
  end

  def task_input
    input = params.require(:task)
    items = input[:items_attributes]
    # Normalize dynamic form indices before applying the field allowlist.
    # This also accepts UUID indices from forms opened before the fix.
    if items.is_a?(ActionController::Parameters) && items.values.all? { |item| item.is_a?(ActionController::Parameters) }
      input[:items_attributes] = items.values
    end
    input
  end

  def task_params
    attributes = task_input.permit(:title, :description, :assignee_email, :due_on, :priority, :status, :category, :plant,
                                   assignee_emails: [], items_attributes: [ :id, :title, :due_on, :completed, :_destroy ])
    legacy_assignee = attributes.delete(:assignee_email)
    attributes[:assignee_emails] = [ legacy_assignee ] if legacy_assignee && !attributes.key?(:assignee_emails)
    attributes
  end
end
