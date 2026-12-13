FactoryBot.define do
  factory :standing do
    contest { nil }
    rank { 1 }
    user_name { "MyString" }
    rating_at_that_time { 1 }
    submission_count { 1 }
    accepted { 1 }
    penalty { 1 }
    score { 1 }
    elapsed { "" }
  end
end
