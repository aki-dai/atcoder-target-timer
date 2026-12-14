# アプリの構成

AtCoderの大会データから目標時間の推定係数を**更新バッチで事前に計算**し、公開画面では**Railsが係数を使って目標時間を表示**する。利用者の計測と履歴は**ブラウザー内で完結**する。

ここではリポジトリの実装と設定から確認できる構成を示す。稼働環境のサービス名やデプロイ方法を示す図ではない。

## 全体構成

```mermaid
flowchart LR
    subgraph Browser["利用者のブラウザー"]
        UI["画面・タイマー<br/>Turbo / Stimulus / Chart.js"]
        History[("localStorage<br/>計測履歴")]
        UI <-->|保存・読込| History
    end

    subgraph App["同じRailsアプリのコード"]
        Web["公開Web<br/>Puma / Rails・ERB"]
        Batch["手動の更新バッチ<br/>RailsのRakeタスク"]
        Fit["推定処理<br/>Python子プロセス"]
        Batch -->|問題IDを渡して起動| Fit
    end

    UI <-->|HTTP：画面・JSON| Web
    Web -->|問題・係数・中央値を読む| DB[("PostgreSQL")]
    Batch -->|取り込み・集計| DB
    Fit -->|中央値を読み、係数を保存| DB
    Batch -->|Active Storageで順位表JSON・CSVを読み書き| Files[("ファイル保存先")]
    Batch -->|大会一覧・順位表を取得| AtCoder["AtCoder"]
    Batch -->|難易度を取得| Problems["AtCoder Problems"]
```

公開Webと手動バッチは別プロセスで動く。画面へのアクセスをきっかけに順位表を取得したり、Pythonで推定し直したりすることはない。また、計測履歴をRailsやPostgreSQLに送信する処理はない。

## 画面を開いてから履歴に残すまで

1. **問題を選ぶ。** `/` は問題一覧とタイマーの入口。`/problem_search` では、保存済みの係数から目標時間を計算して問題を絞り込む。共有URLの `task_name` と `rating` は[共有URLコントローラー](../app/javascript/controllers/timer_permalink_controller.js)がフォームに反映する。
2. **目標時間を表示する。** `/timer` は [`ContestTask#target_time_for_rating`](../app/models/contest_task.rb) で係数を使って秒数を計算し、Turbo Frame用のHTMLを返す。詳細を開くと `/timer_details` が中央値と係数をJSONで返し、[グラフのコントローラー](../app/javascript/controllers/solve_time_chart_controller.js)がChart.jsで描画する。
3. **計測結果を保存する。** [タイマーのコントローラー](../app/javascript/controllers/timer_controller.js)が経過時間を計測し、結果を `localStorage` の `att_history_v2` に保存する。`/histories` は画面の枠を配信し、[履歴のコントローラー](../app/javascript/controllers/history_controller.js)が保存済みの結果の表示・検索・CSV入出力を行う。別の端末や、ドメインなどが異なるオリジンには自動で共有されない。

[ルート定義](../config/routes.rb)と[画面のコントローラー](../app/controllers/timers_controller.rb)がWeb側の入口。CSSはTailwind、JavaScriptの依存は[importmap](../config/importmap.rb)で管理し、詳細グラフ用のChart.jsはCDNから読み込む。

本番では [`TargetTimeParameter`](../app/models/target_time_parameter.rb) が係数をRailsプロセス内にキャッシュする。キャッシュにない問題の係数はDBから読み直すが、既存の係数を更新した場合、稼働中のWebプロセスに旧値が残ることがある。

## 順位表から目標時間を作る

次の図は集計対象がある場合の正常系。処理の再実行や失敗時の扱いは[運用手順](runbook.md)に分けている。

```mermaid
flowchart TD
    Import["AtCoderから大会一覧と未取り込みの順位表を取得"]
    Difficulty["AtCoder Problemsから問題の難易度を更新"]
    Aggregate["難易度が変わった問題の順位表を再取り込みし、解答時間と中央値を集計"]
    Fit["Pythonで中央値から推定係数を求め、PostgreSQLに保存"]
    Archive["元データの一部をCSVで添付し、対応するDBレコードを削除"]

    Import --> Difficulty --> Aggregate --> Fit --> Archive
```

- [`atcoder:import_latest_contests`](../lib/tasks/atcoder_pipeline.rake) が処理を順に呼び出す。対話端末で入力するAtCoderのセッションは順位表の取得にだけ使い、保存しない。取得した順位表JSONはActive Storageへ添付し、作業ディレクトリの `standings_json/` にも書き出す。
- [`StandingsImporter`](../lib/autoload/standings_importer.rb) が参加者の解答時間とレーティング帯ごとの中央値を集計する。[`estimate_params.py`](../script/python_modules/estimate_params.py) は、保存済みの中央値から `T(R) = a × exp(k × R) + b × R + c` の係数を推定する。Webが参照する集計結果は `standing_solve_time_median_bins` と `target_time_parameters` に残る。
- [CSV出力処理](../app/services/contest_task_aggregation_artifact_service.rb)は、順位表・問題別結果・個別の解答時間をCSVとして添付し、対応する元レコードを削除する。

## ローカルと本番設定の違い

- **ローカル:** PostgreSQLとディスク上のActive Storageを使う。`bin/rails demo:load` で[架空の順位表](../db/demo/standings.json)と画面確認用の固定係数を投入できる。AtCoder認証・Python・本番DBやGCSは不要。試し方は[README](../README.md#ローカルで試す)を参照。
- **本番向け設定:** [README](../README.md#supabase-本番db)ではDBにSupabase、[本番のRails設定](../config/environments/production.rb)ではActive StorageにGoogle Cloud Storageを使う。依存先の設定は [`config/database.yml`](../config/database.yml) と [`config/storage.yml`](../config/storage.yml) にある。
- **ビルド・公開:** [`Dockerfile`](../Dockerfile) は本番イメージを組み立て、Cloud Runを想定した `PORT` 指定で公開Webを起動する。[GitHub Actions](../.github/workflows/ci.yml) はlintと監査を行うが、デプロイは行わない。現行のデプロイ先の実設定やリリース手順は、この構成図の範囲外。

画面の細かな挙動と確認例は[アプリ仕様](specification.md)、設計・運用上の判断は[意思決定記録](decisions/README.md)にまとめている。
