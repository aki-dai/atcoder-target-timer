class Contest < ApplicationRecord
  has_many :contest_tasks, dependent: :destroy
  has_many :standings, dependent: :destroy
  has_many :task_results, through: :standings

  has_one_attached :standings_json
  has_one_attached :standings_csv

  def save_standings_from_json
    return if standings_json.blank?

    json_data = standings_json.download
    json_data = JSON.parse(json_data)

    transaction do
      # ContestTaskの保存
      contest_tasks_map = {} # task_screen_name => contest_task_id

      json_data["TaskInfo"]&.each do |task_info|
        ct = contest_tasks.find_or_initialize_by(
          task_screen_name: task_info["TaskScreenName"]
        )
        ct.contest_screen_name = contest_screen_name 
        ct.assignment = task_info["Assignment"]
        ct.task_name = task_info["TaskName"]
        ct.save!
        contest_tasks_map[task_info["TaskScreenName"]] = ct.id
      end

      standings_attributes = []
      task_results_attributes = []

      now = Time.current

      # TODO: standingsもupsert_allできるようにする

      json_data["StandingsData"]&.each do |data|
        standing = standings.find_or_initialize_by(user_name: data["UserScreenName"])

        total_result = data["TotalResult"] || {}

        standing.assign_attributes(
          rank: data["Rank"],
          rating_at_that_time: data["OldRating"],
          competition_count: data["Competitions"],
          rated: data["IsRated"],
          submission_count: total_result["Count"] || 0,
          accepted: total_result["Accepted"] || 0,
          penalty: total_result["Penalty"] || 0,
          score: total_result["Score"] || 0,
          elapsed: total_result["Elapsed"] || 0,
          user_deleted: data["UserIsDeleted"] || false
        )
        standing.save!

        # TaskResultの保存用データを収集

        # 各タスクの処理
        # contest_tasksを参照するように修正

        json_data["TaskInfo"]&.each do |task_info|
          task_screen_name = task_info["TaskScreenName"]
          contest_task_id = contest_tasks_map[task_screen_name]

          result = data["TaskResults"]&.dig(task_screen_name)
          is_accepted = result && (result["Score"].to_i > 0)

          # TaskResultの保存は結果がある場合のみ
          if result && contest_task_id
             task_results_attributes << {
              standing_id: standing.id,
              contest_task_id: contest_task_id,
              task_screen_name: task_screen_name,
              submission_count: result["Count"] || 0,
              accepted: is_accepted ? result["Failure"] : 0,
              penalty: result["Penalty"] || 0,
              score: result["Score"] || 0,
              elapsed: result["Elapsed"] || 0,
              submission_id: result["SubmissionID"],
              created_at: now,
              updated_at: now
            }
          end
        end
      end

      # TaskResultの一括保存 (upsert_all)
      if task_results_attributes.any?
        TaskResult.upsert_all(
          task_results_attributes,
          unique_by: %i[standing_id contest_task_id]
        )
      end
    end
  end

  def abc?
    contest_screen_name.start_with?("abc")
  end

  def arc?
    contest_screen_name.start_with?("arc")
  end

  def agc?
    contest_screen_name.start_with?("agc")
  end
end
