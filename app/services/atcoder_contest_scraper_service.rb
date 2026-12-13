class AtcoderContestScraperService
  def initialize
    @agent = Mechanize.new
    @agent.user_agent_alias = 'Windows Chrome'
    # サーバー負荷軽減のため、リクエストごとに1秒待機
    @agent.history_added = Proc.new { sleep 1.0 }
  end

  def scrape
    page_number = 1

    loop do
      break unless scrape_page(page_number)
      page_number += 1
    end
  end
  # 1ページ目に掲載されたコンテストを返す。既存のコンテストも含む。
  def scrape_first_page
    scrape_page(1)
  end

  private

  # 指定ページのみをスクレイピングする
  def scrape_page(page_number)
    url = "https://atcoder.jp/contests/archive?page=#{page_number}"
    Rails.logger.info "Scraping page #{page_number}: #{url}"

    begin
      page = @agent.get(url)
    rescue Mechanize::ResponseCodeError => e
      Rails.logger.error "Failed to fetch page #{page_number}: #{e.message}"
      return false
    end

    # 指定されたセレクタでテーブルを取得
    table = page.search('#main-container > div.row > div.col-lg-9.col-md-8 > div.panel.panel-default > div > table').first

    unless table
      Rails.logger.info "Table not found on page #{page_number}. Finishing scraping."
      return false
    end

    rows = table.search('tbody tr')

    if rows.empty?
      Rails.logger.info "No rows found on page #{page_number}. Finishing scraping."
      return false
    end

    rows.filter_map { |row| process_row(row) }
  end

  def process_row(row)
    # コンテスト名のリンクを探す
    # 行内のリンクを走査し、/contests/abcXXX 形式のものを探す
    row.search('td a').each do |link|
      href = link['href']
      next unless href&.start_with?('/contests/')

      # URLの末尾を取得 (例: /contests/abc123 -> abc123)
      screen_name = href.split('/').last

      # abc + 数字 の形式かチェック
      if screen_name&.match?(/^abc\d+$/)
        contest_name = link.text.strip
        # 1つの行から複数のコンテストを拾うことは通常ないため、見つかったらこの行は終了
        return save_contest(screen_name, contest_name)
      end
    end
  end

  def save_contest(screen_name, name)
    contest = Contest.find_or_initialize_by(contest_screen_name: screen_name)

    # 既存レコードがある場合は更新しない
    if contest.persisted?
      Rails.logger.info "Contest already exists: #{screen_name}. Skipping update."
      return contest
    end

    contest.contest_name = name
    if contest.save
      Rails.logger.info "Saved contest: #{screen_name} - #{name}"
      contest
    else
      Rails.logger.error "Failed to save contest #{screen_name}: #{contest.errors.full_messages.join(', ')}"
      nil
    end
  end
end
