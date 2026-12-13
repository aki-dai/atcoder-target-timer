require "open3"
require "timeout"

class AtcoderParameterEstimationService
  def initialize
    @python_script_path = Rails.root.join("script/python_modules/estimate_params.py")
  end

  def estimate(contest_task, timeout_seconds: 120)
    Rails.logger.info "Starting parameter estimation for contest: #{contest_task.task_screen_name}"

    # データベース接続情報を環境変数として渡す
    database_url = ENV["DATABASE_URL"]
    env = if database_url.present?
      { "DATABASE_URL" => database_url }
    else
      cfg = ActiveRecord::Base.connection_db_config
      {
        "POSTGRES_DB" => cfg.database,
        "POSTGRES_USER" => cfg.configuration_hash[:username] || ENV["POSTGRES_USER"] || "postgres",
        "POSTGRES_PASSWORD" => cfg.configuration_hash[:password] || ENV["POSTGRES_PASSWORD"] || "password",
        "POSTGRES_HOST" => cfg.host || ENV["POSTGRES_HOST"] || "db",
        "POSTGRES_PORT" => cfg.configuration_hash[:port] || ENV["POSTGRES_PORT"] || "5432"
      }
    end

    # Pythonスクリプトを実行
    # python3がパスに通っている前提
    command = "python3 #{@python_script_path} #{contest_task.id}"

    # Open3を使って標準出力・標準エラー出力をキャプチャしつつ実行
    wait_thr = nil
    process_pid = nil
    status = nil

    begin
      Open3.popen3(env, command) do |stdin, stdout, stderr, wait_thr_inner|
        stdin.close
        wait_thr = wait_thr_inner
        process_pid = wait_thr.pid

        # 別スレッドでプロセスの完了を待つ（status を共有するために配列を使用）
        status_container = []
        wait_thread = Thread.new do
          status_container[0] = wait_thr.value
        end

        # 5秒のタイムアウトでプロセスの完了を待つ
        unless wait_thread.join(timeout_seconds)
          # タイムアウト: スレッドを中断してプロセスを強制終了
          wait_thread.kill
          raise Timeout::Error, "Process execution timed out"
        end

        # プロセスが完了したので、status を取得
        status = status_container[0]

        # 出力を読み取る（プロセスが終了しているのでブロックしない）
        stdout_text = stdout.read
        stderr_text = stderr.read

        if status.success?
          Rails.logger.info "Parameter estimation completed successfully for #{contest_task.task_screen_name}."
          Rails.logger.info "Output: #{stdout_text}" if stdout_text.present?
          return true
        else
          Rails.logger.error "Parameter estimation failed for #{contest_task.task_screen_name}."
          Rails.logger.error "Error: #{stderr_text}" if stderr_text.present?
          raise "Parameter estimation failed: #{stderr_text}"
        end
      end
    rescue Timeout::Error
      Rails.logger.warn "Parameter estimation timed out after #{timeout_seconds} seconds for #{contest_task.task_screen_name}."

      # プロセスを強制終了
      if process_pid
        begin
          # まず SIGTERM で終了を試みる
          Process.kill("TERM", process_pid)
          sleep 0.5

          # まだ生きている場合は SIGKILL で強制終了
          begin
            Process.kill(0, process_pid) # プロセスの存在確認
            Process.kill("KILL", process_pid)
          rescue Errno::ESRCH
            # すでに終了している場合
          end
        rescue Errno::ESRCH, Errno::ECHILD
          # プロセスが既に終了している場合
        end
      end

      raise "Parameter estimation timed out after 5 seconds"
    end
  end
end
