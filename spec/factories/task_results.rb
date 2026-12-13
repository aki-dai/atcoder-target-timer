FactoryBot.define do
  factory :task_result do
    task_screen_name { "MyString" }
    standing { nil }
    submission_count { 1 }
    accepted { 1 }
    penalty { 1 }
    score { 1 }
    elapsed { "" }
    submission_id { "" }
  end
end
