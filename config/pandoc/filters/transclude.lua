-- transclude.lua - Pandoc Lua filter: text defined once, shown wherever referred.
--
-- Define a text once as a span:    [Battery lasts 6 hours.]{#battery}
-- Refer to it with an empty link:  [](#battery)
-- Output shows the span's text in place of each reference. A link with a
-- label, [see](#battery), stays a link. An id with no span stays as it is.
--
-- Run: pandoc main.md --lua-filter=transclude.lua
-- ~/dot/install.sh links this file into Pandoc's user data directory.
-- Same syntax on yank in Vim: ~/dot/config/vim/plugin/md_transclude.vim
local defs = {}

local function collect(el)
  if el.identifier ~= "" then defs[el.identifier] = el.content end
end

local function replace(el)
  local id = el.target:match("^#(.+)$")
  if id and #el.content == 0 and defs[id] then return defs[id] end
end

return {
  { Span = collect },
  { Link = replace },
}
