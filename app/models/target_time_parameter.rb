class TargetTimeParameter < ApplicationRecord
  belongs_to :contest_task

  CACHE_KEY = "target_time_parameters/all".freeze
  CACHE_EXPIRES_IN = 1.week

  # 全パラメータをキャッシュから取得（なければDBから取得してキャッシュ）
  def self.all_cached
    Rails.cache.fetch(CACHE_KEY, expires_in: CACHE_EXPIRES_IN) do
      all.includes(:contest_task).index_by(&:contest_task_id).transform_values do |param|
        {
          a: param.a,
          b: param.b,
          c: param.c,
          k: param.k
        }
      end
    end
  end

  # キャッシュに存在しない場合は、DBから直接取得を試みる（新規追加されたパラメータに対応）
  def self.for_task_cached(contest_task_id)
    cached_params = all_cached
    param_hash = cached_params[contest_task_id]

    # キャッシュに存在しない場合は、DBから直接取得を試みる
    if param_hash.nil?
      param = find_by(contest_task_id: contest_task_id)
      return nil if param.nil?

      {
        a: param.a,
        b: param.b,
        c: param.c,
        k: param.k
      }
    else
      param_hash
    end
  end

  # キャッシュをクリア
  def self.clear_cache
    Rails.cache.delete(CACHE_KEY)
  end
end
