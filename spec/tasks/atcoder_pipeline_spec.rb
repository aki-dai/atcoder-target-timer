require 'rails_helper'
require 'rake'

RSpec.describe 'atcoder:import_latest_contests' do
  let(:task) { Rake::Task['atcoder:import_latest_contests'] }

  before(:context) do
    Rake.application.rake_require('tasks/atcoder_pipeline', [ Rails.root.join('lib').to_s ])
    Rake::Task.define_task(:environment) unless Rake::Task.task_defined?(:environment)
  end

  before { task.reenable }

  it '対話端末がなければ外部アクセスせず中断する' do
    allow($stdin).to receive(:tty?).and_return(false)
    expect($stdin).not_to receive(:getpass)
    expect(AtcoderContestScraperService).not_to receive(:new)

    expect { task.invoke }.to raise_error(SystemExit) { |error| expect(error.status).not_to eq(0) }
      .and output(/対話端末から実行してください/).to_stderr
  end

  it '空欄・EOF・複数のCookieを含む入力では外部アクセスしない' do
    allow($stdin).to receive(:tty?).and_return(true)
    expect(AtcoderContestScraperService).not_to receive(:new)

    [ '', nil, 'REVEL_SESSION=sample; other=value' ].each do |input|
      task.reenable
      allow($stdin).to receive(:getpass).and_return(input)

      expect { task.invoke }.to raise_error(SystemExit).and output(/セッションIDが未入力か、形式が不正/).to_stderr
    end
  end

  it '取得に失敗した第1ページのコンテストを次の手動入力で再試行できる' do
    agent = Mechanize.new
    page = Nokogiri::HTML(<<~HTML)
      <div id="main-container"><div class="row"><div class="col-lg-9 col-md-8">
        <div class="panel panel-default"><div><table><tbody><tr>
          <td><a href="/contests/abc999">架空のコンテスト</a></td>
        </tr></tbody></table></div></div>
      </div></div></div>
    HTML
    allow(Mechanize).to receive(:new).and_return(agent)
    allow(agent).to receive(:get).with('https://atcoder.jp/contests/archive?page=1').and_return(page)
    allow($stdin).to receive(:tty?).and_return(true)
    expect($stdin).to receive(:getpass).with(/REVEL_SESSION/).twice.and_return('sample-expired', 'REVEL_SESSION=sample-valid')
    expect(AtcoderStandingsJsonFetchService).to receive(:call).with(contest_screen_name: 'abc999', session_id: 'sample-expired').ordered.and_return(nil)
    expect(AtcoderStandingsJsonFetchService).to receive(:call).with(contest_screen_name: 'abc999', session_id: 'sample-valid').ordered.and_return(true)
    difficulty_fetcher = instance_double(DifficultyFetchService, fetch_and_save: { updated_task_ids: [], skipped_task_names: [] })
    expect(DifficultyFetchService).to receive(:new).once.and_return(difficulty_fetcher)

    expect { task.invoke }.to raise_error(SystemExit).and output(/順位表を取り込めませんでした: abc999/).to_stderr
    task.reenable

    expect { task.invoke }.not_to raise_error
    expect(Contest.where(contest_screen_name: 'abc999').count).to eq(1)
  end
end
