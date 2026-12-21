--!nonstrict
-- ! Web: search the web, or open what was typed when it looks like a URL. Opens in a new window of the default
-- browser (Zen would otherwise route a link from another app into its Little Zen popup).
-- The engine is the "Web search engine" setting (Settings -> Plugins -> Spotlight), Brave Search unless changed.
local M = { id = "web", section = "Web", symbol = "!", hint = "Search the web, or enter a URL" }

local Ctx = require("./ctx.luau")

local ENGINE = "https://search.brave.com/search?q=%s"

-- Spotlight Settings → General's engine, or Brave if it's empty; an engine without %s gets the search on the end
function M.engine()
  local e = Ctx.prefs.engine
  if type(e) ~= "string" or noctalia.string.trim(e) == "" then e = ENGINE end
  e = noctalia.string.trim(e)
  if not e:find("%%s") then e ..= "%s" end
  return e
end

-- "github.com", "https://x.y/z", "localhost:3000" -> a URL to open; anything with spaces or without a dot -> nil.
local function toUrl(text)
  if text:find("%s") then return nil end
  if text:match("^%a[%w+.-]*://") then return text end
  if text:match("^localhost[:/]?") or text:match("^[%w-]+%.[%w.-]+[:/]?") then
    if text:match("^[%d.]+$") then return nil end   -- a number like 3.14 isn't a site
    return "https://" .. text
  end
  return nil
end

function M.query(term, done)
  local out = {}
  local url = toUrl(term)
  if url then
    table.insert(out, { id = url, title = "Open " .. term, subtitle = url, glyph = "external-link" })
  end
  local e = M.engine()
  local q = noctalia.string.urlEncode(term)
  table.insert(out, {
    id = e:gsub("%%s", function() return q end),
    title = "Search the web for “" .. term .. "”",
    subtitle = e:match("^%a[%w+.-]*://([^/?#]+)") or e,
    glyph = "world-search",
  })
  done(out)
end

-- $1 = the URL. A browser that takes --new-window (Firefox- and Chromium-based ones) gets it in a full new window,
-- which also skips Zen's space routing; anything else, or a default browser that can't be found, goes to xdg-open.
M.NEW_WINDOW = [[
d=$(xdg-mime query default x-scheme-handler/https 2>/dev/null); bin=
if [ -n "$d" ]; then
  for dir in "${XDG_DATA_HOME:-$HOME/.local/share}" $(printf %s "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}" | tr : ' '); do
    if [ -f "$dir/applications/$d" ]; then
      bin=$(sed -n 's/^Exec=\([^ ]*\).*/\1/p' "$dir/applications/$d" | head -n 1); break
    fi
  done
fi
case "${bin##*/}" in
  *zen*|*firefox*|*librewolf*|*floorp*|*waterfox*|*chrom*|*brave*|*vivaldi*|*opera*|*thorium*|*edge*)
    command -v "$bin" >/dev/null 2>&1 && exec "$bin" --new-window "$1" ;;
esac
exec xdg-open "$1"
]]

function M.activate(row)
  noctalia.runAsync({ "sh", "-c", M.NEW_WINDOW, "sh", row.id })
end

return M
