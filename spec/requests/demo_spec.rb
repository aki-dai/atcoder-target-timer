require "rails_helper"
require "rake"
require "tmpdir"

RSpec.describe "タイマーのローカルデモ", type: :request do
  let(:contest) { Contest.find_by!(contest_screen_name: "demo_practice") }
  let(:problem) { contest.contest_tasks.find_by!(task_screen_name: "demo_practice_b") }

  before(:context) do
    Rake.application.rake_require("tasks/demo", [ Rails.root.join("lib").to_s ])
    Rake::Task.define_task(:environment) unless Rake::Task.task_defined?(:environment)
  end

  around do |example|
    storage = ActiveStorage::Blob.service
    original_root = storage.root
    Dir.mktmpdir("atcoder-timer-demo") do |directory|
      storage.root = directory
      example.run
    ensure
      storage.root = original_root
    end
  end

  before { load_demo }

  def load_demo
    rake_task = Rake::Task["demo:load"]
    rake_task.reenable
    rake_task.invoke
  end

  it "前の正解時刻との差分を集計し、未正解者も残す" do
    times = problem.standings_solve_times.order(rating_at_that_time: :desc)

    expect(times.pluck(:solve_time, :solved)).to eq([ [ 90, true ], [ 120, true ], [ 100_000, false ] ])
    bin = problem.standing_solve_time_median_bins.find_by!(least_rating: 1200)
    expect(bin).to have_attributes(solve_time_median: 120, solve_count: 2, all_count: 3)
  end

  it "レーティング1200の目標時間と詳細グラフの集計値を返す" do
    get timer_path, params: { contest_task_id: problem.id, target_rating: 1200 }

    expect(response).to have_http_status(:ok)
    timer = Nokogiri::HTML.fragment(response.body).at_css("turbo-frame#timer_frame [data-controller='timer']")
    expect(timer&.[]("data-timer-target-time-value")).to eq("120")

    get timer_details_path, params: { contest_task_id: problem.id }, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include(
      "task_screen_name" => "demo_practice_b",
      "bins" => include(
        a_hash_including("least_rating" => 1220, "solve_time_median" => 105, "solve_count" => 2, "all_count" => 2)
      )
    )
  end

  it "同じ順位表を再投入してもデータを重複させない" do
    load_demo

    expect(Contest.where(contest_screen_name: "demo_practice").count).to eq(1)
    expect(contest.contest_tasks.count).to eq(2)
    expect(contest.standings.count).to eq(3)
    expect(contest.task_results.count).to eq(5)
    expect(problem.standings_solve_times.count).to eq(3)
    expect(problem.standing_solve_time_median_bins.where(least_rating: 1220).count).to eq(1)
    expect(TargetTimeParameter.where(contest_task: problem).count).to eq(1)
    expect(ActiveStorage::Attachment.where(record: contest, name: "standings_json").count).to eq(1)
  end

  it "順位表の添付ファイルが欠けていても再投入できる" do
    blob = contest.standings_json.blob
    blob.service.delete(blob.key)

    load_demo

    expect(contest.reload.standings_json.download).to eq(Rails.root.join("db/demo/standings.json").binread)
    expect(contest.standings.count).to eq(3)
  end
end
