# AtCoder Target Timer

AtCoderの過去問を練習するときに、目標レーティングから解答時間の目安を表示し、実際にかかった時間を記録するアプリです。

## ローカルで試す

Ruby（[`.ruby-version`](.ruby-version) を参照）、Bundler、PostgreSQLを用意します。既定の接続先は [`config/database.yml`](config/database.yml) の `127.0.0.1:5432` です。`DATABASE_URL` を設定済みの場合は、開発用のローカルDBを指していることを確認してください。

```sh
bin/setup --skip-server
bin/rails demo:load
bin/rails tailwindcss:build
bin/rails server
```

1. [デモの共有URL](http://localhost:3000/?task_name=demo_practice_b&rating=1200)を開きます。フォームから試す場合は `demo_practice` の `B サンプル B` とレーティング `1200` を選びます。
2. 目標時間が `02:00` と表示されます。「スタート」から「解けた!」を押すと、結果が記録されます。
3. 「履歴」ページで記録を確認できます。「詳細データ」を開くと、集計の棒と推定曲線を確認できます。

デモは架空の順位表と固定の推定係数を使います。AtCoderへのログイン、Pythonの実行、本番DB・GCSへのアクセスは不要です。サンプル問題は実在しないため、画面のAtCoderへの問題リンク先は利用できません。詳細グラフのChart.jsはCDNから読み込みます。デモデータを投入したときに開発サーバーが起動済みなら、係数キャッシュを反映するためサーバーを再起動してください。

CSSを変更しながら開発する場合は、監視が動くローカル環境で `bin/dev`（RailsとTailwindの監視）も利用できます。

## テストと開発資料

開発用とは別のテスト用ローカルDBを使用します。`DATABASE_URL` を設定している場合、テスト実行時にも優先されるため、テスト用の接続先に切り替えてください。

```sh
RAILS_ENV=test bin/rails db:prepare
RAILS_ENV=test bundle exec rspec spec/requests/demo_spec.rb
```

- [アプリの構成図とデータの流れ](docs/architecture.md)
- [仕様と確認例](docs/specification.md)
- [更新バッチの運用手順](docs/runbook.md)
- [意思決定記録](docs/decisions/README.md)
- [AIエージェント向けの作業ガイド](AGENTS.md)

## Cloud Storage (GCS)

本番のActive StorageはGCSを使います。実行環境はADC（Workload Identity等）で認証する前提です。

Rails credentialsの `gcp` に以下を設定します（実際の値を平文でコミットしません）。

* `project_id` - GCPのプロジェクトID
* `bucket_name` - 保存先のバケット名

必要な権限:

* 実行環境のサービスアカウントに対象バケットの `roles/storage.objectAdmin`（または必要最小限の権限）

補足:

* Direct Uploadを使う場合は、バケットにCORS設定が必要です。

## Supabase (本番DB)

本番DBは Supabase の Transaction pooler を使う前提です。

必要な環境変数:

* `DATABASE_URL` - Supabaseの接続URL（例: `postgresql://user:pass@host:6543/db?sslmode=require`）
* 現在の [`config/database.yml`](config/database.yml) では、primary / cache / queue / cable が `DATABASE_URL` を参照します。

確認手順（本番コンテナ内で実行）:

* Rails接続:
  * `bin/rails runner 'puts ActiveRecord::Base.connection.select_value("SELECT 1")'`
* Solid Cache/Queue/Cable:
  * `bin/rails runner 'puts ActiveRecord::Base.connection.select_value("SELECT COUNT(*) FROM solid_cache_entries")'`
  * `bin/rails runner 'puts ActiveRecord::Base.connection.select_value("SELECT COUNT(*) FROM solid_queue_jobs")'`
  * `bin/rails runner 'puts ActiveRecord::Base.connection.select_value("SELECT COUNT(*) FROM solid_cable_messages")'`
更新バッチの実行前確認や、途中失敗時の確認箇所は [運用手順](docs/runbook.md) を参照してください。
