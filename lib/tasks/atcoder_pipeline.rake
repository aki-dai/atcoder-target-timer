require 'io/console'

namespace :atcoder do
  desc 'AtCoderのセッションIDを対話入力し、順位表の取り込みとパラメータ推定を実行する'
  task import_latest_contests: :environment do
    abort '対話端末から実行してください。引数・環境変数からの入力には対応しません。' unless $stdin.tty?

    session_id = $stdin.getpass('AtCoderの REVEL_SESSION の値を入力してください（非表示）: ')&.delete_prefix('REVEL_SESSION=')
    abort 'AtCoderのセッションIDが未入力か、形式が不正です。' unless AtcoderStandingsJsonFetchService.valid_session_id?(session_id)

    Rails.logger.info '[rake atcoder:import_latest_contests] 1ページ目のコンテスト一覧をスクレイピングします'
    contests = AtcoderContestScraperService.new.scrape_first_page
    abort 'AtCoderのコンテスト一覧を取得できませんでした。' unless contests

    pending_contests = contests.uniq(&:id).reject do |contest|
      contest.standings_json.attached? && contest.contest_tasks.exists?
    end
    Rails.logger.info "[rake atcoder:import_latest_contests] 順位表の取得対象: #{pending_contests.size}件"

    pending_contests.each do |contest|
      ok = AtcoderStandingsJsonFetchService.call(contest_screen_name: contest.contest_screen_name, session_id: session_id)

      unless ok
        abort "順位表を取り込めませんでした: #{contest.contest_screen_name}。セッションの有効性と取得ログを確認してください。"
      end
    end

    Rails.logger.info '[rake atcoder:import_latest_contests] Difficultyを更新します'
    result = DifficultyFetchService.new.fetch_and_save
    Rails.logger.info "[rake atcoder:import_latest_contests] Difficulty更新結果: updated_tasks=#{result[:updated_task_ids].length} skipped_tasks=#{result[:skipped_task_names].length}"

    new_contest_tasks = ContestTask.where(id: result[:updated_task_ids])
    Rails.logger.info "[rake atcoder:import_latest_contests] 推定対象のContestTask件数: #{new_contest_tasks.count}"

    new_contest_tasks_by_contest = new_contest_tasks.group_by(&:contest)

    new_contest_tasks_by_contest.each do |contest, contest_tasks|
      next unless contest

      Rails.logger.info "[rake atcoder:import_latest_contests] 順位表JSONから再取り込みします: #{contest&.contest_screen_name}"
      contest.save_standings_from_json
      contest_tasks.each do |contest_task|
        Rails.logger.info "[rake atcoder:import_latest_contests] 解答時間解析を行います: #{contest&.contest_screen_name} / #{contest_task.task_screen_name}"
        StandingsImporter.update_solve_time_analytics(contest_task)
      end

      contest_tasks.each do |contest_task|
        Rails.logger.info "[rake atcoder:import_latest_contests] CSV出力と削除を実行します: #{contest&.contest_screen_name} / #{contest_task.task_screen_name}"
        ContestTaskAggregationArtifactService.call_for_contest_task(contest_task)
      end

      Rails.logger.info "[rake atcoder:import_latest_contests] CSV出力と削除を実行します: #{contest&.contest_screen_name} / standings"
      ContestTaskAggregationArtifactService.call_for_contest(contest)
    end

    Rails.logger.info '[rake atcoder:import_latest_contests] 完了しました'
  end
end
