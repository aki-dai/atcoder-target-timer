require 'rails_helper'

RSpec.describe AtcoderStandingsJsonFetchService do
  subject(:fetcher) { described_class.new(contest_screen_name: 'abc999', session_id: session_id) }

  let(:session_id) { 'sample%2Fsession==' }
  let(:url) { 'https://atcoder.jp/contests/abc999/standings/json' }
  let(:attachment) { instance_double(ActiveStorage::Attached::One) }
  let(:contest) { instance_double(Contest, standings_json: attachment) }
  let(:agent) { Mechanize.new }

  before do
    allow(Contest).to receive(:find_by!).with(contest_screen_name: 'abc999').and_return(contest)
    allow(Mechanize).to receive(:new).and_return(agent)
    allow(fetcher).to receive(:sleep).with(10)
  end

  it '入力したセッションIDをAtCoderへのリクエストだけに使い、順位表を取り込む' do
    body = { TaskInfo: [], StandingsData: [] }.to_json
    allow(agent).to receive(:get).with(url, [], nil, { 'Cookie' => "REVEL_SESSION=#{session_id}", 'Accept' => 'application/json' }) do
      expect(agent.redirect_ok).to be(false)
      Mechanize::File.new(URI(url), nil, body, '200')
    end
    allow(FileUtils).to receive(:mkdir_p).with(Rails.root.join('standings_json'))
    allow(File).to receive(:binwrite).with(Rails.root.join('standings_json/abc999.json'), body)
    expect(attachment).to receive(:attach) do |io:, filename:, content_type:|
      expect(io.read).to eq(body)
      expect(filename).to eq('abc999.json')
      expect(content_type).to eq('application/json')
    end
    expect(contest).to receive(:save_standings_from_json)

    expect(fetcher.call).to be(true)
  end

  it 'リダイレクト時はレスポンスやセッションIDをログに出さず、添付を保存しない' do
    allow(agent).to receive(:get).once.and_return(Mechanize::File.new(URI(url), nil, session_id, '302'))
    expect(attachment).not_to receive(:attach)
    expect(Rails.logger).to receive(:error).with("[AtcoderStandingsJsonFetchService] 順位表を取得できません: HTTP 302 (#{url})")

    expect(fetcher.call).to be_nil
  end

  it 'HTTP 200でも順位表ではないJSONを添付しない' do
    allow(agent).to receive(:get).and_return(Mechanize::File.new(URI(url), nil, '{"error":"invalid session"}', '200'))
    expect(attachment).not_to receive(:attach)

    expect(fetcher.call).to be_nil
  end
end
