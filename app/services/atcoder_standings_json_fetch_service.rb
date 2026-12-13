require 'mechanize'
require 'json'
require 'fileutils'

class AtcoderStandingsJsonFetchService
  BASE_URL = 'https://atcoder.jp'.freeze
  # RFC 6265 の cookie-octet。空白・区切り文字・改行は受け付けない。
  SESSION_ID_FORMAT = /\A[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]+\z/n

  def self.valid_session_id?(session_id)
    session_id.is_a?(String) && SESSION_ID_FORMAT.match?(session_id.b)
  end

  # 戻り値: 取り込み成功時はtrue、取得や取り込みの失敗時はnil。
  def self.call(contest_screen_name:, session_id:)
    new(contest_screen_name: contest_screen_name, session_id: session_id).call
  end

  def initialize(contest_screen_name:, session_id:)
    raise ArgumentError, 'AtCoderのセッションIDが不正です' unless self.class.valid_session_id?(session_id)

    @contest = Contest.find_by!(contest_screen_name: contest_screen_name)
    @contest_screen_name = contest_screen_name
    @session_id = session_id
    @url = "#{BASE_URL}/contests/#{contest_screen_name}/standings/json"
  end

  def call
    agent = Mechanize.new
    agent.user_agent_alias = 'Windows Mozilla'
    # 期限切れ等でリダイレクトされても、Cookieを別のURLへ渡さない。
    agent.redirect_ok = false

    Rails.logger.info "[AtcoderStandingsJsonFetchService] リクエスト開始: #{@url}"
    headers = { 'Cookie' => "REVEL_SESSION=#{@session_id}", 'Accept' => 'application/json' }
    response = agent.get(@url, [], nil, headers)
    # リクエストした後は、10秒待機。
    sleep(10)

    return log_error("順位表を取得できません: HTTP #{response.code.to_i}") unless response.code.to_i == 200
    return log_error('予期しないレスポンスタイプ') unless response.is_a?(Mechanize::File)

    body = response.body
    body = body.dup.force_encoding('UTF-8').scrub if body.encoding == Encoding::ASCII_8BIT
    json_data = JSON.parse(body)
    unless json_data.is_a?(Hash) && json_data['TaskInfo'].is_a?(Array) && json_data['StandingsData'].is_a?(Array)
      return log_error('順位表JSONの形式が不正です')
    end

    standings_json_dir = Rails.root.join('standings_json')
    FileUtils.mkdir_p(standings_json_dir)

    @contest.standings_json.attach(
      io: StringIO.new(body),
      filename: "#{@contest_screen_name}.json",
      content_type: 'application/json'
    )
    @contest.save_standings_from_json
    File.binwrite(standings_json_dir.join("#{@contest_screen_name}.json"), body)

    Rails.logger.info "[AtcoderStandingsJsonFetchService] 取り込み成功: #{@url}"
    true
  rescue JSON::ParserError
    log_error('JSONの読み取りに失敗しました')
  rescue Mechanize::ResponseCodeError => e
    log_error("順位表を取得できません: HTTP #{e.response_code.to_i}")
  rescue StandardError => e
    log_error("予期しないエラー: #{e.class}")
  end

  private

  def log_error(message)
    # レスポンス本文や例外メッセージに含まれる認証情報をログに残さない。
    Rails.logger.error "[AtcoderStandingsJsonFetchService] #{message} (#{@url})"
    nil
  end
end
