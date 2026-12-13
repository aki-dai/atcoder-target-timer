class TimersController < ApplicationController
  def index
    @contests = Contest.order(contest_screen_name: :desc).includes(contest_tasks: :target_time_parameter)
  end

  def timer
    @contest_task = ContestTask.includes(:contest, :target_time_parameter).find_by(id: params[:contest_task_id])
    @target_rating = params[:target_rating].to_i

    @target_time_sec =
      if @contest_task.nil? || params[:target_rating].blank?
        nil
      else
        # 目標時間は 99:59:59（= 359,999 秒）を上限に丸める
        sec = @contest_task.target_time_for_rating(@target_rating)
        [[sec.to_f, 0].max, 359_999].min
      end

    render :timer, layout: false
  end

  def details
    contest_task = ContestTask.includes(:contest, :target_time_parameter).find_by(id: params[:contest_task_id])
    return render json: { error: "not_found" }, status: :not_found if contest_task.nil?

    bins = StandingSolveTimeMedianBin
      .where(contest_task_id: contest_task.id)
      .where("solve_time_median <= ?", 6000)
      .order(:least_rating)
      .pluck(:least_rating, :solve_time_median, :weight, :solve_count, :all_count)
      .map do |least_rating, solve_time_median, weight, solve_count, all_count|
        {
          least_rating: least_rating,
          solve_time_median: solve_time_median,
          weight: weight,
          solve_count: solve_count,
          all_count: all_count
        }
      end

    # キャッシュからパラメータを取得
    param_hash = TargetTimeParameter.for_task_cached(contest_task.id)
    render json: {
      contest_screen_name: contest_task.contest&.contest_screen_name,
      task_screen_name: contest_task.task_screen_name,
      task_name: contest_task.task_name,
      assignment: contest_task.assignment,
      target_time_parameter: param_hash,
      bins: bins
    }
  end
end


