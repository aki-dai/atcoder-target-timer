module ApplicationHelper
  def rating_badge_color_classes(rating)
    r = rating.to_i

    if r >= 2800
      'bg-[#FF0000] text-white'
    elsif r >= 2400
      'bg-[#FF8000] text-white'
    elsif r >= 2000
      'bg-[#C0C000] text-white'
    elsif r >= 1600
      'bg-[#0000FF] text-white'
    elsif r >= 1200
      'bg-[#00C0C0] text-white'
    elsif r >= 800
      'bg-[#008000] text-white'
    elsif r >= 400
      'bg-[#804000] text-white'
    elsif r >= 1
      'bg-[#808080] text-white'
    else
      'bg-[#000000] text-white'
    end
  end

  def nav_item(label, path)
    class_name = 'inline-flex items-center justify-center rounded-2xl px-4 py-2 text-sm font-semibold'
    if current_page?(path)
      content_tag(:span, label, class: "#{class_name} bg-blue-600 text-white")
    else
      link_to label, path, class: "#{class_name} bg-white text-slate-700 ring-1 ring-slate-200 hover:bg-slate-50"
    end
  end
end
