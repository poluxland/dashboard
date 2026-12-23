class Task < ApplicationRecord
  CATEGORIES = { "safety" => "Seguridad", "people" => "Personas", "operations" => "Operaciones" }.freeze
  PLANTS = %w[LCA PTM VTS N/A].freeze
  has_many :comments, class_name: "TaskComment", dependent: :destroy
  has_many :items, class_name: "TaskItem", dependent: :destroy
  has_many :notifications, class_name: "TaskNotification", dependent: :destroy
  accepts_nested_attributes_for :items, allow_destroy: true, reject_if: :all_blank
  validates :category, inclusion: { in: CATEGORIES.keys }
  validates :plant, inclusion: { in: PLANTS }
  before_save :sync_checklist_status
  after_save :queue_new_assignments, if: :saved_change_to_assignee_emails?

  def completion_percentage
    return 0 if items.empty?
    (100.0 * items.count(&:completed?) / items.size).round
  end

  private

  def sync_checklist_status
    checklist = items.to_a
    return unless checklist.any? { |item| item.new_record? || item.marked_for_destruction? || item.will_save_change_to_completed? }

    remaining = checklist.reject(&:marked_for_destruction?)
    if remaining.any? && remaining.all?(&:completed?)
      self.status = "done"
    elsif status == "done" && remaining.any? { |item| !item.completed? }
      self.status = "in_progress"
    end
  end

  def queue_new_assignments
    previous_emails, current_emails = saved_change_to_assignee_emails
    (current_emails - Array(previous_emails)).each do |email|
      notifications.create!(kind: "assigned", recipient: email, deduplication_key: "assigned:#{id}:#{SecureRandom.uuid}")
    end
  end

  public

  STATUSES = { "pending" => "Pendiente", "in_progress" => "En curso", "done" => "Terminada" }.freeze
  PRIORITIES = { "normal" => "Normal", "high" => "Alta", "urgent" => "Urgente" }.freeze
  normalizes :creator_email, with: ->(email) { email.strip.downcase }
  normalizes :assignee_emails, with: ->(emails) { emails.filter_map { |email| email.to_s.strip.downcase.presence }.uniq }
  validates :title, :assignee_emails, :creator_email, presence: true
  validates :title, length: { maximum: 200 }
  validates_each :assignee_emails do |task, attribute, emails|
    if Array(emails).any? { |email| !email.match?(/\A[^\s@]+@msindustrial\.cl\z/) }
      task.errors.add(attribute, "deben ser correos de msindustrial.cl")
    end
  end
  validates :status, inclusion: { in: STATUSES.keys }
  validates :priority, inclusion: { in: PRIORITIES.keys }
  scope :ordered, -> { order(Arel.sql("due_on ASC NULLS LAST"), created_at: :desc) }
  scope :assigned_to, ->(email) { where("assignee_emails @> ARRAY[?]::varchar[]", email.to_s.strip.downcase) }

  scope :matching, ->(query) {
    if query.present?
      pattern = "%#{sanitize_sql_like(query.downcase.tr('áéíóúü', 'aeiouu'))}%"
      where(<<~SQL, term: pattern)
        translate(lower(concat_ws(' ', tasks.title, tasks.description, tasks.plant,
          tasks.creator_email, array_to_string(tasks.assignee_emails, ' '))), 'áéíóúü', 'aeiouu') LIKE :term
        OR tasks.id IN (SELECT task_id FROM task_items
          WHERE translate(lower(title), 'áéíóúü', 'aeiouu') LIKE :term)
        OR tasks.id IN (SELECT task_id FROM task_comments
          WHERE translate(lower(body), 'áéíóúü', 'aeiouu') LIKE :term)
      SQL
    end
  }
end
