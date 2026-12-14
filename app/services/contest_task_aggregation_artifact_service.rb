require 'csv'
require 'stringio'

class ContestTaskAggregationArtifactService
  def self.call_for_contest(contest)
    new(contest: contest).call_for_contest
  end

  def self.call_for_contest_task(contest_task)
    new(contest_task: contest_task).call_for_contest_task
  end

  def initialize(contest: nil, contest_task: nil)
    @contest_task = contest_task
    @contest = contest || contest_task&.contest
  end

  # contest単位の集計成果物（standings）を出力して、DB上のstandingsを削除します。
  def call_for_contest
    return false if @contest.nil?

    standings_scope = @contest.standings
    contest_name = @contest.contest_screen_name || "contest_#{@contest.id}"

    ActiveRecord::Base.transaction do
      standings_csv = build_csv(standings_scope)
      attach_csv(@contest.standings_csv, "#{contest_name}_standings.csv", standings_csv)
      standings_scope.delete_all
    end

    true
  end

  # contest_task単位の集計成果物（task_results / standings_solve_times）を出力して、該当データを削除します。
  def call_for_contest_task
    return false if @contest_task.nil?
    return false if @contest.nil?

    task_results_scope = @contest.task_results.where(task_screen_name: @contest_task.task_screen_name)
    solve_times_scope = @contest_task.standings_solve_times

    ActiveRecord::Base.transaction do
      task_results_csv = build_csv(task_results_scope)
      solve_times_csv = build_csv(solve_times_scope)

      base_name = build_base_name
      attach_csv(@contest_task.task_results_csv, "#{base_name}_task_results.csv", task_results_csv)
      attach_csv(@contest_task.standings_solve_times_csv, "#{base_name}_standings_solve_times.csv", solve_times_csv)

      task_results_scope.delete_all
      solve_times_scope.delete_all
    end

    true
  end

  private

  def build_csv(relation)
    columns = relation.klass.column_names

    CSV.generate(headers: true) do |csv|
      csv << columns
      relation.find_each do |record|
        csv << columns.map { |column| record.public_send(column) }
      end
    end
  end

  def attach_csv(attachment, filename, content)
    attachment.attach(
      io: StringIO.new(content),
      filename: filename,
      content_type: 'text/csv'
    )
  end

  def build_base_name
    contest_name = @contest.contest_screen_name || "contest_#{@contest.id}"
    task_name = @contest_task.task_screen_name || "task_#{@contest_task.id}"
    "#{contest_name}_#{task_name}"
  end
end
