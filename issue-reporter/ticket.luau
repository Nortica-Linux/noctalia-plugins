--!nonstrict
local url = "https://github.com/Nortica-Linux/nortica/issues/new"

function update()
  barWidget.setGlyph("ticket")
  barWidget.setGlyphColor("primary")
  barWidget.setTooltip(noctalia.tr("tooltip"))
end

function onClick()
  if not noctalia.runAsync({ "xdg-open", url }) then
    noctalia.notifyError(noctalia.tr("open_error"))
  end
end
