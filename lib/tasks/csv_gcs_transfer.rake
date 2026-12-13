require "csv"
require "google/cloud/storage"
require "tempfile"

namespace :csv_gcs do
  # ローカルDBのデータをCSVとして出力し、GCSへアップロードします。
  #
  # 使い方例:
  #   bundle exec rake csv_gcs:export_contest_task_csvs
  #
  # 任意の絞り込み:
  #   CONTEST_SCREEN_NAME=abc999 bundle exec rake csv_gcs:export_contest_task_csvs
  #   TASK_SCREEN_NAME=abc999_a bundle exec rake csv_gcs:export_contest_task_csvs
  #
  # 出力先プレフィックス（任意）:
  #   IMPORT_GCS_PREFIX=imports/contest_task_csvs bundle exec rake csv_gcs:export_contest_task_csvs
  desc "ローカルDBのstandings/task_results/standings_solve_timesをCSV化してGCSへアップロードする（ContestTask単位）"
  task export_contest_task_csvs: :environment do
    project_id = ENV.fetch("GCP_PROJECT", "atcoder-target-timer")
    bucket_name = ENV.fetch("IMPORT_GCS_BUCKET", "atcoder-target-timer-import")
    prefix = ENV.fetch("IMPORT_GCS_PREFIX", "imports/contest_task_csvs")

    contest_screen_name = ENV["CONTEST_SCREEN_NAME"]
    task_screen_name = ENV["TASK_SCREEN_NAME"]

    storage = Google::Cloud::Storage.new(project_id: project_id)
    bucket = storage.bucket(bucket_name)
    raise "GCS bucket not found: #{bucket_name}" if bucket.nil?

    scope = ContestTask.includes(:contest)
    scope = scope.joins(:contest).where(contests: { contest_screen_name: contest_screen_name }) if contest_screen_name.present?
    scope = scope.where(task_screen_name: task_screen_name) if task_screen_name.present?

    standings_exported = {}
    count = 0
    scope.find_each do |contest_task|
      contest = contest_task.contest
      next if contest.nil?

      csn = contest.contest_screen_name.presence || contest_task.contest_screen_name.presence
      tsn = contest_task.task_screen_name.presence
      raise "contest_screen_name is missing (contest_task_id=#{contest_task.id})" if csn.blank?
      raise "task_screen_name is missing (contest_task_id=#{contest_task.id})" if tsn.blank?

      # standings.csv は contest 単位で 1 つだけ作る（配置先: "#{prefix}/#{csn}/standings.csv"）
      unless standings_exported[csn]
        standings_object_name = "#{prefix}/#{csn}/standings.csv"
        if bucket.file(standings_object_name)
          Rails.logger.info "[csv_gcs:export_contest_task_csvs] skipped standings (already exists): #{csn} (object=#{standings_object_name})"
          puts "skipped standings (already exists): #{csn} (object=#{standings_object_name})"
        else
          tmp = build_csv_tempfile(contest.standings, filename_prefix: "standings_#{csn}")
          begin
            upload_file(bucket, standings_object_name, tmp, content_type: "text/csv")
            Rails.logger.info "[csv_gcs:export_contest_task_csvs] uploaded standings: #{csn}"
            puts "uploaded standings: #{csn}"
          ensure
            begin
              tmp&.close
              tmp&.unlink
            rescue StandardError
              # 失敗しても致命ではないため握りつぶす
            end
          end
        end
        standings_exported[csn] = true
      end

      base = "#{prefix}/#{csn}/#{tsn}"
      directory_prefix = "#{base}/"

      # 既にアップロード済み（= プレフィックス配下に何か存在）ならスキップ
      existing_object = bucket.files(prefix: directory_prefix, max: 1).first
      if existing_object
        Rails.logger.info "[csv_gcs:export_contest_task_csvs] skipped (already exists): #{csn} / #{tsn} (prefix=#{directory_prefix})"
        puts "skipped (already exists): #{csn} / #{tsn} (prefix=#{directory_prefix})"
        next
      end

      # task_results は contest_task ごとに小分け（task_screen_name が一致するものだけ）
      task_results_scope = contest.task_results.where(task_screen_name: tsn)

      task_results_tmp = build_csv_tempfile(task_results_scope, filename_prefix: "task_results_#{csn}_#{tsn}")
      solve_times_tmp = build_csv_tempfile(contest_task.standings_solve_times, filename_prefix: "standings_solve_times_#{csn}_#{tsn}")

      begin
        upload_file(bucket, "#{base}/task_results.csv", task_results_tmp, content_type: "text/csv")
        upload_file(bucket, "#{base}/standings_solve_times.csv", solve_times_tmp, content_type: "text/csv")
      ensure
        begin
          task_results_tmp&.close
          task_results_tmp&.unlink
        rescue StandardError
          # 失敗しても致命ではないため握りつぶす
        end

        begin
          solve_times_tmp&.close
          solve_times_tmp&.unlink
        rescue StandardError
          # 失敗しても致命ではないため握りつぶす
        end
      end

      count += 1
      Rails.logger.info "[csv_gcs:export_contest_task_csvs] uploaded: #{csn} / #{tsn}"
      puts "uploaded: #{csn} / #{tsn}"
    end

    Rails.logger.info "[csv_gcs:export_contest_task_csvs] done. contest_tasks=#{count} bucket=#{bucket_name} prefix=#{prefix}"
  end

  # GCS上のCSVを読み込み、本番DBのContestTaskへattachし直します。
  #
  # 使い方例:
  #   IMPORT_GCS_BUCKET=your-bucket GCP_PROJECT=your-project bundle exec rake csv_gcs:attach_contest_task_csvs
  #
  # 既存添付を上書きする場合:
  #   FORCE=1 bundle exec rake csv_gcs:attach_contest_task_csvs
  #
  # 任意の絞り込み:
  #   CONTEST_SCREEN_NAME=abc999 bundle exec rake csv_gcs:attach_contest_task_csvs
  #   TASK_SCREEN_NAME=abc999_a bundle exec rake csv_gcs:attach_contest_task_csvs
  desc "GCS上のCSVを読み込み、ContestTaskのCSV添付にattachし直す"
  task attach_contest_task_csvs: :environment do
    project_id = "atcoder-target-timer"
    bucket_name = "atcoder-target-timer-import"
    prefix = "imports/contest_task_csvs"
    force = ENV["FORCE"].present?

    contest_screen_name = ENV["CONTEST_SCREEN_NAME"]
    task_screen_name = ENV["TASK_SCREEN_NAME"]

    storage = Google::Cloud::Storage.new(project_id: project_id)
    bucket = storage.bucket(bucket_name)
    raise "GCS bucket not found: #{bucket_name}" if bucket.nil?

    scope = ContestTask.includes(:contest)
    scope = scope.joins(:contest).where(contests: { contest_screen_name: contest_screen_name }) if contest_screen_name.present?
    scope = scope.where(task_screen_name: task_screen_name) if task_screen_name.present?

    standings_attached = {}
    count = 0
    scope.find_each do |contest_task|
      contest = contest_task.contest
      next if contest.nil?

      csn = contest.contest_screen_name.presence || contest_task.contest_screen_name.presence
      tsn = contest_task.task_screen_name.presence
      raise "contest_screen_name is missing (contest_task_id=#{contest_task.id})" if csn.blank?
      raise "task_screen_name is missing (contest_task_id=#{contest_task.id})" if tsn.blank?

      base = "#{prefix}/#{csn}/#{tsn}"

      # standings.csv は contest 単位で Contest に attach
      unless standings_attached[contest.id]
        attach_from_gcs!(
          bucket: bucket,
          object_name: "#{prefix}/#{csn}/standings.csv",
          attachment: contest.standings_csv,
          filename: "#{csn}_standings.csv",
          force: force
        )
        standings_attached[contest.id] = true
      end

      attach_from_gcs!(
        bucket: bucket,
        object_name: "#{base}/task_results.csv",
        attachment: contest_task.task_results_csv,
        filename: "#{csn}_#{tsn}_task_results.csv",
        force: force
      )

      attach_from_gcs!(
        bucket: bucket,
        object_name: "#{base}/standings_solve_times.csv",
        attachment: contest_task.standings_solve_times_csv,
        filename: "#{csn}_#{tsn}_standings_solve_times.csv",
        force: force
      )

      count += 1
      Rails.logger.info "[csv_gcs:attach_contest_task_csvs] attached: #{csn} / #{tsn}"
    end

    Rails.logger.info "[csv_gcs:attach_contest_task_csvs] done. contest_tasks=#{count} bucket=#{bucket_name} prefix=#{prefix} force=#{force}"
  end

  # CSVをメモリに貯めずにTempfileへ逐次出力する（大きいテーブルでメモリ爆発しないように）
  def build_csv_tempfile(relation, filename_prefix:)
    tmp = Tempfile.new([ filename_prefix, ".csv" ])

    columns = relation.klass.column_names
    csv = CSV.new(tmp)
    csv << columns

    relation.find_each do |record|
      csv << columns.map { |column| record.public_send(column) }
    end

    tmp.flush
    tmp.rewind
    tmp
  end

  def upload_file(bucket, object_name, tempfile, content_type:)
    tempfile.flush
    bucket.create_file(tempfile.path, object_name, content_type: content_type)
  end

  def attach_from_gcs!(bucket:, object_name:, attachment:, filename:, force:, content_type: "text/csv")
    if attachment.attached?
      return unless force
      attachment.purge
    end

    file = bucket.file(object_name)
    raise "GCS object not found: #{object_name}" if file.nil?

    # google-cloud-storage の download() はTempfileを返す（パス指定なしの場合）
    tmp = file.download
    tmp.rewind

    attachment.attach(
      io: tmp,
      filename: filename,
      content_type: content_type
    )
  ensure
    # 念のため後始末
    begin
      tmp&.close
      tmp&.unlink if tmp.respond_to?(:unlink)
    rescue StandardError
      # 失敗しても致命ではないため握りつぶす
    end
  end

  # ローカルの standings_json/*.json を GCS の import/standings_json 以下へアップロードします。
  #
  # 使い方例:
  #   bundle exec rake csv_gcs:upload_standings_json
  #
  # 任意の絞り込み:
  #   CONTEST_SCREEN_NAME=abc999 bundle exec rake csv_gcs:upload_standings_json
  #
  # 上書きする場合:
  #   FORCE=1 bundle exec rake csv_gcs:upload_standings_json
  desc "ローカルのstandings_jsonをGCSへアップロードする（import/standings_json配下）"
  task upload_standings_json: :environment do
    project_id = ENV.fetch("GCP_PROJECT", "atcoder-target-timer")
    bucket_name = ENV.fetch("IMPORT_GCS_BUCKET", "atcoder-target-timer-import")
    prefix = ENV.fetch("STANDINGS_JSON_GCS_PREFIX", "imports/standings_json")
    force = ENV["FORCE"].present?

    contest_screen_name = ENV["CONTEST_SCREEN_NAME"]

    standings_json_dir = Rails.root.join("standings_json")
    raise "standings_json directory not found: #{standings_json_dir}" unless Dir.exist?(standings_json_dir)

    storage = Google::Cloud::Storage.new(project_id: project_id)
    bucket = storage.bucket(bucket_name)
    raise "GCS bucket not found: #{bucket_name}" if bucket.nil?

    pattern =
      if contest_screen_name.present?
        file_path = standings_json_dir.join("#{contest_screen_name}.json")
        raise "standings_json file not found: #{file_path}" unless File.exist?(file_path)
        file_path.to_s
      else
        standings_json_dir.join("*.json").to_s
      end

    uploaded = 0
    skipped = 0

    Dir.glob(pattern).sort.each do |file_path|
      filename = File.basename(file_path)
      object_name = "#{prefix}/#{filename}"

      if !force && bucket.file(object_name)
        Rails.logger.info "[csv_gcs:upload_standings_json] skipped (already exists): #{object_name}"
        puts "skipped (already exists): #{object_name}"
        skipped += 1
        next
      end

      bucket.create_file(file_path, object_name, content_type: "application/json")
      Rails.logger.info "[csv_gcs:upload_standings_json] uploaded: #{object_name}"
      puts "uploaded: #{object_name}"
      uploaded += 1
    end

    Rails.logger.info "[csv_gcs:upload_standings_json] done. uploaded=#{uploaded} skipped=#{skipped} bucket=#{bucket_name} prefix=#{prefix}"
  end

  # GCS 上の import/standings_json/*.json を読み込み、本番DBの Contest へ attach し直します。
  #
  # 使い方例:
  #   bundle exec rake csv_gcs:attach_standings_json
  #
  # 既存添付を上書きする場合:
  #   FORCE=1 bundle exec rake csv_gcs:attach_standings_json
  #
  # 任意の絞り込み:
  #   CONTEST_SCREEN_NAME=abc999 bundle exec rake csv_gcs:attach_standings_json
  desc "GCS上のstandings_jsonを読み込み、Contestのstandings_jsonにattachし直す"
  task attach_standings_json: :environment do
    project_id = ENV.fetch("GCP_PROJECT", "atcoder-target-timer")
    bucket_name = ENV.fetch("IMPORT_GCS_BUCKET", "atcoder-target-timer-import")
    prefix = ENV.fetch("STANDINGS_JSON_GCS_PREFIX", "imports/standings_json")
    force = ENV["FORCE"].present?

    contest_screen_name = ENV["CONTEST_SCREEN_NAME"]

    storage = Google::Cloud::Storage.new(project_id: project_id)
    bucket = storage.bucket(bucket_name)
    raise "GCS bucket not found: #{bucket_name}" if bucket.nil?

    scope = Contest.all
    scope = scope.where(contest_screen_name: contest_screen_name) if contest_screen_name.present?

    count = 0
    scope.find_each do |contest|
      csn = contest.contest_screen_name.presence
      raise "contest_screen_name is missing (contest_id=#{contest.id})" if csn.blank?

      object_name = "#{prefix}/#{csn}.json"

      attach_from_gcs!(
        bucket: bucket,
        object_name: object_name,
        attachment: contest.standings_json,
        filename: "#{csn}.json",
        force: force,
        content_type: "application/json"
      )

      count += 1
      Rails.logger.info "[csv_gcs:attach_standings_json] attached: #{csn} (object=#{object_name})"
    end

    Rails.logger.info "[csv_gcs:attach_standings_json] done. contests=#{count} bucket=#{bucket_name} prefix=#{prefix} force=#{force}"
  end
end
