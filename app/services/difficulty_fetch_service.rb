require "net/http"
require "json"

class DifficultyFetchService
  RESOURCE_URL = "https://kenkoooo.com/atcoder/resources/problem-models.json".freeze

  def fetch_and_save
    uri = URI.parse(RESOURCE_URL)
    res = Net::HTTP.get_response(uri)
    unless res.is_a?(Net::HTTPSuccess)
      raise "Failed to fetch difficulty json: HTTP #{res.code}"
    end

    json = JSON.parse(res.body)
    updated_task_ids = []
    skipped_task_names = []

    json.each do |task_screen_name, info|
      next unless task_screen_name.is_a?(String)
      next unless info.is_a?(Hash)

      difficulty = info["difficulty"]
      next if difficulty.nil?

      ct = ContestTask.find_by(task_screen_name: task_screen_name)
      unless ct
        skipped_task_names << task_screen_name
        next
      end

      next if ct.difficulty == difficulty.to_i

      ct.update!(difficulty: difficulty.to_i)
      updated_task_ids << ct.id
    end

    { updated_task_ids: updated_task_ids, skipped_task_names: skipped_task_names }
  end
end
