require "cgi"
require "open3"
require "shellwords"
require "timeout"

class EstimateTaskDifficultyService
  def initialize(python_bin: "python3")
    @python_bin = python_bin
    @python_script_path = Rails.root.join("script/estimate_task_difficulty.py")
  end

  # contest_screen_name を指定すると対象コンテストのみ推定する
  # update_db=true の場合、contest_tasks.difficulty を更新する
  #
  # 戻り値:
  # - success: true/false
  # - stdout: 標準出力
  # - stderr: 標準エラー出力
  def call(
    contest_screen_name: nil,
    update_db: false,
    plot_dir: nil,
    min_competition_count: 1,
    include_unrated: false,
    min_samples: 200,
    min_solved: 20,
    min_unsolved: 20,
    l2: 1e-4,
    timeout_seconds: 120
  )
    Rails.logger.info "Starting task difficulty estimation..."

    unless File.exist?(@python_script_path)
      raise "Python script not found: #{@python_script_path}"
    end

    env = python_env_for_db
    command = build_command(
      contest_screen_name: contest_screen_name,
      update_db: update_db,
      plot_dir: plot_dir,
      min_competition_count: min_competition_count,
      include_unrated: include_unrated,
      min_samples: min_samples,
      min_solved: min_solved,
      min_unsolved: min_unsolved,
      l2: l2
    )

    stdout_text = ""
    stderr_text = ""
    status = nil
    process_pid = nil

    begin
      Open3.popen3(env, command) do |stdin, stdout, stderr, wait_thr|
        stdin.close
        process_pid = wait_thr.pid

        Timeout.timeout(timeout_seconds) do
          stdout_text = stdout.read
          stderr_text = stderr.read
          status = wait_thr.value
        end
      end
    rescue Timeout::Error
      Rails.logger.warn "Task difficulty estimation timed out after #{timeout_seconds} seconds."
      kill_process(process_pid)
      raise "Task difficulty estimation timed out after #{timeout_seconds} seconds"
    end

    if status&.success?
      Rails.logger.info "Task difficulty estimation completed successfully."
      Rails.logger.info "Output: #{stdout_text}" if stdout_text.present?
      return { success: true, stdout: stdout_text, stderr: stderr_text }
    end

    Rails.logger.error "Task difficulty estimation failed."
    Rails.logger.error "Output: #{stdout_text}" if stdout_text.present?
    Rails.logger.error "Error: #{stderr_text}" if stderr_text.present?
    raise "Task difficulty estimation failed: #{stderr_text}"
  end

  private

  def build_command(
    contest_screen_name:,
    update_db:,
    plot_dir:,
    min_competition_count:,
    include_unrated:,
    min_samples:,
    min_solved:,
    min_unsolved:,
    l2:
  )
    args = []
    args << @python_script_path.to_s
    args << "--min-competition-count #{Integer(min_competition_count)}"
    args << "--min-samples #{Integer(min_samples)}"
    args << "--min-solved #{Integer(min_solved)}"
    args << "--min-unsolved #{Integer(min_unsolved)}"
    args << "--l2 #{Float(l2)}"

    if contest_screen_name.present?
      args << "--contest #{Shellwords.escape(contest_screen_name)}"
    end

    if include_unrated
      args << "--include-unrated"
    end

    if plot_dir.present?
      args << "--plot-dir #{Shellwords.escape(plot_dir)}"
    end

    if update_db
      args << "--update-db"
    end

    "#{@python_bin} #{args.join(" ")}"
  end

  # RailsのDB接続情報を Python に渡すための環境変数を構築する
  # Python側は DATABASE_URL があれば database.yml を読まずにそれを優先する
  def python_env_for_db
    database_url = ENV["DATABASE_URL"]
    return { "DATABASE_URL" => database_url } if database_url.present?

    cfg = ActiveRecord::Base.connection_db_config
    host = cfg.host.presence || "127.0.0.1"
    port = cfg.configuration_hash[:port].presence || 5432
    user = cfg.configuration_hash[:username].presence || "postgres"
    password = cfg.configuration_hash[:password].presence || ""
    database = cfg.database

    url_user = CGI.escape(user)
    url_pass = CGI.escape(password)

    { "DATABASE_URL" => "postgres://#{url_user}:#{url_pass}@#{host}:#{port}/#{database}" }
  end

  def kill_process(pid)
    return if pid.nil?

    begin
      Process.kill("TERM", pid)
      sleep 0.5
      begin
        Process.kill(0, pid)
        Process.kill("KILL", pid)
      rescue Errno::ESRCH
      end
    rescue Errno::ESRCH, Errno::ECHILD
    end
  end
end


