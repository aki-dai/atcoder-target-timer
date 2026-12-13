require 'digest/md5'

namespace :demo do
  desc '架空の順位表を取り込み、タイマーを試せるデータを作成する（開発・テスト用）'
  task load: :environment do
    abort 'demo:load は開発・テスト環境でのみ実行できます。' unless Rails.env.local?

    fixture_path = Rails.root.join('db/demo/standings.json')
    contest = Contest.find_or_initialize_by(contest_screen_name: 'demo_practice')
    contest.update!(contest_name: '架空の練習コンテスト')

    blob = contest.standings_json.blob
    checksum = Digest::MD5.file(fixture_path).base64digest
    unless blob && blob.checksum == checksum && blob.service.exist?(blob.key)
      File.open(fixture_path, 'rb') do |io|
        contest.standings_json.attach(io: io, filename: 'demo_practice.json', content_type: 'application/json')
      end
    end
    contest.save_standings_from_json

    contest.transaction do
      contest.contest_tasks.find_by!(task_screen_name: 'demo_practice_a').update!(difficulty: 300)
      task = contest.contest_tasks.find_by!(task_screen_name: 'demo_practice_b')
      task.update!(difficulty: 1000)
      StandingsImporter.import_standings_solve_times(task)
      StandingsImporter.import_standing_solve_time_median_bins(task)

      # 少数のサンプルからフィッティングせず、画面確認用の係数を使う。
      parameter = task.target_time_parameter || task.build_target_time_parameter
      parameter.update!(a: 200.0, b: 0.0, c: 60.0, k: -0.001)
    end

    TargetTimeParameter.clear_cache
    puts 'デモデータを準備しました: /?task_name=demo_practice_b&rating=1200'
  end
end
