require 'json'
require 'set'

class StandingsImporter
  def self.import_all
    import_json
    DifficultyFetchService.new.fetch_and_save

    ContestTask.includes(:contest).find_each do |contest_task|
      contest_name = contest_task.contest&.contest_name
      Rails.logger.info "Updating solve time analytics for #{contest_name} / #{contest_task.task_screen_name}..."
      update_solve_time_analytics(contest_task)
      Rails.logger.info "Successfully updated solve time analytics for #{contest_name} / #{contest_task.task_screen_name}."
    end

    TargetTimeParameter.clear_cache
    TargetTimeParameter.all_cached
    Rails.logger.info 'TargetTimeParameter cache cleared and preloaded successfully'
  end

  def self.import_json
    Dir.glob(Rails.root.join('standings_json', '*.json')).each do |file_path|
      filename = File.basename(file_path, '.json')
      contest_screen_name = filename

      contest = Contest.find_by(contest_screen_name: contest_screen_name)

      unless contest
        Rails.logger.warn "Contest not found: #{contest_screen_name}. Skipping..."
        next
      end

      Rails.logger.info "Importing standings for #{contest_screen_name}..."

      # JSONファイルを読み込む
      json_content = File.read(file_path)
      json_data = JSON.parse(json_content)

      # ActiveStorageでJSONファイルを保存（ファイルとしてアタッチ）
      contest.standings_json.attach(
        io: File.open(file_path),
        filename: File.basename(file_path),
        content_type: 'application/json'
      )

      # データの保存処理を実行
      contest.save_standings_from_json

      Rails.logger.info "Successfully imported standings for #{contest_screen_name}."
    end
  end

  def self.update_solve_time_analytics(contest_task)
    contest_name = contest_task.contest&.contest_name
    Rails.logger.info "Updating solve time analytics for #{contest_name} / #{contest_task.task_screen_name}..."
    import_standings_solve_times(contest_task)
    import_standing_solve_time_median_bins(contest_task)
    estimate_target_time_parameters(contest_task)
    Rails.logger.info "Successfully updated solve time analytics for #{contest_name} / #{contest_task.task_screen_name}."
  end

  def self.import_standings_solve_times(contest_task)
    contest = contest_task.contest
    contest_name = contest&.contest_name
    Rails.logger.info "Importing StandingsSolveTime for #{contest_name} / #{contest_task.task_screen_name}..."

    StandingsSolveTime.where(contest_task_id: contest_task.id).delete_all

    standings_solve_time_data = []
    standings = contest.standings.preload(:task_results).where(user_deleted: false)

    standings.find_each do |standing|
      task_results = standing.task_results

      # 正解したタスクを抽出して経過時間順にソート
      solved_results = task_results.find_all { |tr| (tr.accepted || 0) > 0 }.sort_by { |tr| tr.elapsed || 0 }

      # タスクIDごとの解決時間を計算してマップに保存
      solve_times_map = {} # task_id => solve_time (seconds)
      previous_elapsed = 0

      solved_results.each do |tr|
        elapsed_seconds = (tr.elapsed || 0) / 1_000_000_000.0
        previous_elapsed_seconds = previous_elapsed / 1_000_000_000.0

        # 差分を計算
        solve_time = elapsed_seconds - previous_elapsed_seconds
        solve_time = [ solve_time, 0 ].max # 念のため負にならないように

        solve_times_map[tr.contest_task_id] = solve_time.to_i

        previous_elapsed = tr.elapsed || 0
      end

      solved = false
      solve_time = 100000

      if solve_times_map.key?(contest_task.id)
        solved = true
        solve_time = solve_times_map[contest_task.id]
      end

      standings_solve_time_data << {
        contest_task_id: contest_task.id,
        standing_id: standing.id,
        rating_at_that_time: standing.rating_at_that_time,
        competition_count: standing.competition_count,
        solved: solved,
        solve_time: solve_time,
        created_at: Time.current,
        updated_at: Time.current
      }
    end

    if standings_solve_time_data.any?
      StandingsSolveTime.insert_all(standings_solve_time_data)
    end

    Rails.logger.info "Successfully imported StandingsSolveTime for #{contest_name} / #{contest_task.task_screen_name}."
  end

  def self.import_standing_solve_time_median_bins(contest_task)
    contest = contest_task.contest
    contest_name = contest&.contest_name
    Rails.logger.info "Importing StandingSolveTimeMedianBin for #{contest_name} / #{contest_task.task_screen_name}..."

    contest_tasks = contest.contest_tasks.to_a
    contest_tasks_ids = contest_tasks.map(&:id)
    StandingSolveTimeMedianBin.where(contest_task_id: contest_task.id).delete_all

    # 有効ユーザーを絞り込む
    # 各参加者について「rating_at_that_time - 400 以下の難易度の問題」を全て正解しているなら有効ユーザーとする
    difficulties_by_task_id = {}
    contest_tasks.each do |t|
      next if t.difficulty.nil?
      difficulties_by_task_id[t.id] = t.difficulty
    end

    standing_ratings = contest.standings.where(user_deleted: false).pluck(:id, :rating_at_that_time)
    standing_ids = standing_ratings.map(&:first)
    solved_pairs = TaskResult.where(
      contest_task_id: contest_tasks_ids,
      standing_id: standing_ids
    ).where('accepted > 0').pluck(:standing_id, :contest_task_id)

    solved_by_standing = Hash.new { |h, k| h[k] = Set.new }
    solved_pairs.each do |sid, tid|
      solved_by_standing[sid] << tid
    end

    valid_standing_ids = []
    standing_ratings.each do |sid, rating|
      next if rating.nil?

      threshold_diff = rating - 400
      required_task_ids = difficulties_by_task_id.select { |_tid, diff| diff <= threshold_diff }.keys

      if required_task_ids.all? { |tid| solved_by_standing[sid].include?(tid) }
        valid_standing_ids << sid
      end
    end

    return if valid_standing_ids.empty?

    # 降順で取得 (rating_at_that_time DESC)
    targets = StandingsSolveTime.where(
      contest_task_id: contest_task.id,
      competition_count: 10..,
      standing_id: valid_standing_ids
    ).order(rating_at_that_time: :desc).pluck(:rating_at_that_time, :solve_time)

    return if targets.empty?

    bins_data = []

    # インクリメンタルな中央値計算
    # targetsはレーティング降順

    current_times = [] # solve_timeの集合(ソート済み)
    current_ratings = [] # ratingの集合(ソート済み)

    max_rating_start = 2800
    current_threshold = max_rating_start

    # 処理効率のため、targetsを上からなめていく

    target_index = 0
    total_targets = targets.size
    solve_count = 0

    # データを全件追加し終わるまでループ
    # その中でthreshold判定を行う

    while target_index < total_targets
      # 1件追加
      rating = targets[target_index][0]
      solve_time = targets[target_index][1]
      if solve_time < 100000
        solve_count += 1
      end

      # solve_timeを挿入
      idx = current_times.bsearch_index { |x| x >= solve_time }
      if idx
        current_times.insert(idx, solve_time)
      else
        current_times.push(solve_time)
      end

      # ratingを挿入
      idx_r = current_ratings.bsearch_index { |x| x >= rating }
      if idx_r
        current_ratings.insert(idx_r, rating)
      else
        current_ratings.push(rating)
      end

      target_index += 1

      # 現在の集合のレーティング中央値を計算
      current_median_rating = calculate_median_from_sorted(current_ratings)

      # 中央値が現在の閾値を下回った場合、記録して閾値を更新
      while current_median_rating <= current_threshold
        median_solve_time = calculate_median_from_sorted(current_times)

        bins_data << {
          contest_task_id: contest_task.id,
          least_rating: current_threshold,
          solve_time_median: median_solve_time,
          weight: current_times.size,
          solve_count: solve_count,
          all_count: current_times.size,
          created_at: Time.current,
          updated_at: Time.current
        }

        current_threshold -= 20
      end
    end

    # 下からの中央値も追加する
    # rating_at_that_time が低い順に集合へ追加し、rating が 20*n の境界に到達した瞬間の solve_time 中央値を記録する
    targets_asc = targets.reverse
    current_times_from_bottom = []
    current_ratings_from_bottom = []

    current_threshold = 20
    max_rating_threshold = 2800
    solve_count_from_bottom = 0

    targets_asc.each do |rating, solve_time|
      idx = current_times_from_bottom.bsearch_index { |x| x >= solve_time }
      if idx
        current_times_from_bottom.insert(idx, solve_time)
      else
        current_times_from_bottom.push(solve_time)
      end

      idx_r = current_ratings_from_bottom.bsearch_index { |x| x >= rating }
      if idx_r
        current_ratings_from_bottom.insert(idx_r, rating)
      else
        current_ratings_from_bottom.push(rating)
      end

      if solve_time < 100000
        solve_count_from_bottom += 1
      end

      current_median_rating_from_bottom = calculate_median_from_sorted(current_ratings_from_bottom)

      while current_median_rating_from_bottom >= current_threshold && current_threshold <= max_rating_threshold
        median_solve_time = calculate_median_from_sorted(current_times_from_bottom)
        bins_data << {
          contest_task_id: contest_task.id,
          least_rating: current_threshold,
          solve_time_median: median_solve_time,
          weight: current_times_from_bottom.size,
          solve_count: solve_count_from_bottom,
          all_count: current_times_from_bottom.size,
          created_at: Time.current,
          updated_at: Time.current
        }
        current_threshold += 20
      end
    end

    if bins_data.any?
      StandingSolveTimeMedianBin.insert_all(bins_data)
    end

    Rails.logger.info "Successfully imported StandingSolveTimeMedianBin for #{contest_name} / #{contest_task.task_screen_name}."
  end

  def self.calculate_median(array)
    return 0 if array.empty?
    sorted = array.sort
    len = sorted.length
    (sorted[(len - 1) / 2] + sorted[len / 2]) / 2
  end

  def self.calculate_median_from_sorted(sorted_array)
    return 0 if sorted_array.empty?
    len = sorted_array.length
    (sorted_array[(len - 1) / 2] + sorted_array[len / 2]) / 2
  end

  def self.estimate_target_time_parameters(contest_task)
    contest_name = contest_task.contest&.contest_name
    Rails.logger.info "Estimating target time parameters for #{contest_name} / #{contest_task.task_screen_name}..."

    service = AtcoderParameterEstimationService.new
    service.estimate(contest_task)

    # パラメータ更新後にキャッシュをクリア
    TargetTimeParameter.clear_cache

    Rails.logger.info "Successfully estimated target time parameters for #{contest_name} / #{contest_task.task_screen_name}."
  end
end
