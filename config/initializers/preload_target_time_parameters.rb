# Rails起動時にTargetTimeParameterのキャッシュを事前ロードする
Rails.application.config.after_initialize do
  begin
    # データベース接続が確立された後に実行
    if ActiveRecord::Base.connection.table_exists?('target_time_parameters')
      Rails.logger.info 'Preloading TargetTimeParameter cache...'
      TargetTimeParameter.all_cached
      Rails.logger.info 'TargetTimeParameter cache preloaded successfully'
    end
  rescue => e
    # 起動時のエラーでアプリケーションが起動できないことを防ぐ
    Rails.logger.warn "Failed to preload TargetTimeParameter cache: #{e.message}"
  end
end
