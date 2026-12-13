class ContestTask < ApplicationRecord
  belongs_to :contest
  has_many :task_results, dependent: :destroy
  has_many :standings_solve_times, dependent: :destroy
  has_many :standing_solve_time_median_bins, dependent: :destroy
  has_one :target_time_parameter, dependent: :destroy
  has_one_attached :task_results_csv
  has_one_attached :standings_solve_times_csv

  def target_time_for_rating(rating)
    return nil if rating.nil?

    # キャッシュからパラメータを取得
    param_hash = TargetTimeParameter.for_task_cached(id)
    return nil if param_hash.nil?

    a = param_hash[:a]
    b = param_hash[:b]
    c = param_hash[:c]
    k = param_hash[:k]

    return nil if a.nil? || b.nil? || c.nil? || k.nil?

    (a * Math.exp(k * rating) + b * rating + c).round
  end
end
