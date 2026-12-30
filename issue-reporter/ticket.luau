--!nonstrict
local url = "https://github.com/Nortica-Linux/nortica/issues/new"

function update()
  barWidget.setGlyph("ticket")
  barWidget.setGlyphColor("primary")
  barWidget.setTooltip("New Nortica issue on GitHub")
end

function onClick()
  if not noctalia.runAsync({ "xdg-open", url }) then
    noctalia.notifyError("Couldn’t open the Nortica issue form.")
  end
end
