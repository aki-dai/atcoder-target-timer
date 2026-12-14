# リポジトリ作業ガイド

このガイドはリポジトリ全体に適用する。AtCoderの過去問を練習するために、目標レーティングから解答時間の目安を表示し、タイマーで計測した結果をブラウザーに保存するアプリ。

## 作業前に参照する資料

- [READMEのローカル起動手順](README.md#ローカルで試す): `bin/rails demo:load` で実データや本番環境を使わずに起動・確認できる。
- [アプリの構成図](docs/architecture.md): 公開Webと更新バッチの責務、データの流れ、保存先を確認できる。
- [仕様と確認例](docs/specification.md): 変更後も維持する挙動と、現行では未保証の挙動を区別している。
- [更新バッチの運用手順](docs/runbook.md): 処理順、副作用、失敗時の確認箇所。
- [意思決定記録](docs/decisions/README.md): 仕様や運用などに影響する判断を行ったら、選んだ案、理由、残る課題を追記する。

## コードの入口

- **公開画面**: Rails 8.1 / PostgreSQL、ERB / Turbo / Stimulus / Tailwind。画面の入口は [`config/routes.rb`](config/routes.rb)。JSは [`config/importmap.rb`](config/importmap.rb) で管理する。
- **タイマーと詳細グラフ**: [`TimersController`](app/controllers/timers_controller.rb)、[`app/views/timers/`](app/views/timers/)、[`app/javascript/controllers/`](app/javascript/controllers/)。共有URLは `timer_permalink_controller.js`、グラフは `solve_time_chart_controller.js` を見る。
- **目標時間**: [`ContestTask#target_time_for_rating`](app/models/contest_task.rb) が係数から秒数を計算し、[`TargetTimeParameter`](app/models/target_time_parameter.rb) が係数をキャッシュする。公開画面でPythonを毎回実行する構成ではない。
- **順位表の取り込み・推定**: [`atcoder:import_latest_contests`](lib/tasks/atcoder_pipeline.rake) が外部データ取得から集計・成果物出力までをまとめる。[`StandingsImporter`](lib/autoload/standings_importer.rb) が解答時間と中央値を集計し、[`estimate_params.py`](script/python_modules/estimate_params.py) が係数を推定する。利用者向けの説明は [`about.html.erb`](app/views/pages/about.html.erb)。
- **履歴**: `timer_controller.js` が `localStorage` に書き、`history_controller.js` が表示とCSV入出力を担う。保存キーは `att_history_v2`。履歴のためのサーバー側DBはない。

## ローカルでの起動と確認

- Rubyのバージョンは `.ruby-version`、依存関係は `Gemfile.lock` を参照する。PostgreSQL接続先は [`config/database.yml`](config/database.yml) を確認する。
- セットアップ: ローカルの開発用DBを用意して `bin/setup --skip-server`。デモの起動はREADMEに従い、Tailwindを一度ビルドしてからRailsを起動する。
- テスト: テスト用DBに接続することを確認し、`RAILS_ENV=test bundle exec rspec`。デモの回帰テストは [`spec/requests/demo_spec.rb`](spec/requests/demo_spec.rb)。`pending` は動作確認済みとして数えない。
- Rubyのスタイル確認: `bin/rubocop <変更したRubyファイル>`。CIで実施されるチェックは [`.github/workflows/ci.yml`](.github/workflows/ci.yml) を参照する。
- Python推定を触る場合は、専用のローカルDBと小さなテストデータを使う。実行環境の依存関係は [`Dockerfile`](Dockerfile) と各スクリプトの `import` を照合する。

## 変更時に確認すること

- 作業前に `git status --short` を確認し、既存の変更を保持する。依頼に関係する差分に絞り、新しく書くコードコメントは日本語にする。
- タイマーや履歴の変更では、問題選択から計測・履歴保存までを確認する。共有URL（`task_name` / `rating`）や履歴キー・CSV列を変える場合は、既存のURLや保存済みデータの読み込みも確認する。
- 集計や推定の変更では、データ不足・未正解・再実行の挙動を確認する。式や対象範囲の変更はタイマーと詳細グラフの両方に影響するため、画面の説明も照合する。
- 取り込みRakeタスクは対話端末でAtCoderのセッションIDを入力し、AtCoder・AtCoder Problemsへアクセスする。DBやActive Storageに書き込み、一部の元レコードも削除する。ローカル検証では外部アクセスをスタブし、架空の順位表を使う。本番向け設定やデプロイ手順は [`README.md`](README.md) と実際の設定を照合する。
- AtCoderのセッションCookie、Railsの復号鍵、DB接続情報、実際の順位表は、テストデータや新規コミットに含めない。`.gitignore` は追跡済みファイルには効かないため、公開物を作る場合は `git ls-files` でも確認する。
