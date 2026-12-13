# frozen_string_literal: true

class ProblemSearchesController < ApplicationController
  def index
    @errors = []
    @target_rating_raw = params[:target_rating]
    @time_min_raw = params[:time_min]
    @time_max_raw = params[:time_max]
    @sort = params[:sort].presence || 'time'

    target_rating = parse_rating(@target_rating_raw)
    time_min_sec = parse_time(@time_min_raw)
    time_max_sec = parse_time(@time_max_raw)
    @time_min_sec = time_min_sec
    @time_max_sec = time_max_sec

    if target_rating.nil? && @target_rating_raw.present?
      @errors << '目標レーティングは 0 以上の整数で指定してください。'
    end
    if target_rating.present? && target_rating < 0
      @errors << '目標レーティングは 0 以上で指定してください。'
    end
    if @time_min_raw.present? && time_min_sec.nil?
      @errors << '時間下限の形式が不正です。秒で指定してください。'
    end
    if @time_max_raw.present? && time_max_sec.nil?
      @errors << '時間上限の形式が不正です。秒で指定してください。'
    end
    if time_min_sec.present? && time_max_sec.present? && time_min_sec > time_max_sec
      @errors << '時間下限は時間上限以下にしてください。'
    end
    if @sort.present? && !%w[time contest].include?(@sort)
      @sort = 'time'
    end

    @results = []
    return if @errors.any?
    return if target_rating.blank?

    tasks = ContestTask
      .includes(:contest)
      .joins(:target_time_parameter)
      .to_a

    tasks.each do |task|
      t_sec = task.target_time_for_rating(target_rating)
      next if t_sec.nil? || t_sec == 0
      next if time_min_sec.present? && t_sec < time_min_sec
      next if time_max_sec.present? && t_sec > time_max_sec

      contest = task.contest
      @results << {
        contest_screen_name: contest&.contest_screen_name,
        task_screen_name: task.task_screen_name,
        task_name: task.task_name,
        assignment: task.assignment,
        target_time_sec: t_sec,
        difficulty: task.difficulty,
        task_url: "https://atcoder.jp/contests/#{contest&.contest_screen_name}/tasks/#{task.task_screen_name}",
        contest_task_id: task.id
      }
    end

    @results = sort_results(@results)
  end

  private

  def parse_rating(raw)
    return nil if raw.blank?

    v = raw.to_s.strip
    return nil unless v.match?(/\A\d+\z/)

    v.to_i
  end

  def parse_time(raw)
    return nil if raw.blank?

    v = raw.to_s.strip
    return nil if v.empty?

    # H:MM:SS
    if v.match?(/\A(\d+):(\d{2}):(\d{2})\z/)
      h = Regexp.last_match(1).to_i
      m = Regexp.last_match(2).to_i
      s = Regexp.last_match(3).to_i
      return nil if m >= 60 || s >= 60

      return h * 3600 + m * 60 + s
    end

    # M:SS
    if v.match?(/\A(\d+):(\d{2})\z/)
      m = Regexp.last_match(1).to_i
      s = Regexp.last_match(2).to_i
      return nil if s >= 60

      return m * 60 + s
    end
    # 秒のみ
    if v.match?(/\A\d+\z/)
      return v.to_i
    end

    nil
  end

  def sort_results(results)
    case @sort
    when 'contest'
      results.sort do |a, b|
        c = b[:contest_screen_name].to_s <=> a[:contest_screen_name].to_s
        next c if c != 0

        c = a[:assignment].to_s <=> b[:assignment].to_s
        next c if c != 0

        a[:target_time_sec] <=> b[:target_time_sec]
      end
    else
      results.sort_by { |r| r[:target_time_sec] }
    end
  end
end
