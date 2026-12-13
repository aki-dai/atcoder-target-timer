class Standing < ApplicationRecord
  belongs_to :contest
  has_many :task_results, dependent: :destroy
  has_many :standings_solve_times, dependent: :destroy
end
