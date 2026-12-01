-- transclude.lua - Pandoc Lua filter: text defined once, shown wherever referred.
--
-- Define a text once as a span:    [Battery lasts 6 hours.]{#battery}
-- Refer to it with an empty link:  [](#battery)
-- Output shows the span's text in place of each reference. A link with a
-- label, [see](#battery), stays a link.
-- A span in another file:          [](notes.md#battery)
-- The path is relative to the folder of the first input file (the current
-- folder for stdin), or absolute; %20 stands for a space.
-- A reference stays an empty link when the file or the span is not found.
-- The first span with an id wins.
--
-- Run: pandoc main.md --lua-filter=transclude.lua
-- ~/dot/install.sh links this file into Pandoc's user data directory.
-- Same syntax on yank in Vim: ~/dot/config/vim/plugin/md_transclude.vim
-- Both are held to one sample by ~/dot/tests/test_md_transclude.py.

local files = {} -- path -> { id -> inlines }, or false for an unreadable file

-- { id -> inlines } for every span with an id in doc.
local function spans(doc)
  local found = {}
  doc:walk({
    Span = function(el)
      if el.identifier ~= "" and not found[el.identifier] then
        found[el.identifier] = el.content
      end
    end,
  })
  return found
end

local function base()
  local input = PANDOC_STATE.input_files[1]
  if not input or input == "-" then return "." end
  return pandoc.path.directory(input)
end

-- Spans of the Markdown file a reference names, or false.
local function load(path)
  path = path:gsub("%%20", " ")
  if not pandoc.path.is_absolute(path) then
    path = pandoc.path.join({ base(), path })
  end
  path = pandoc.path.normalize(path)
  if files[path] == nil then
    local fh = io.open(path, "r")
    if fh then
      local text = fh:read("a")
      fh:close()
      files[path] = spans(pandoc.read(text, "markdown"))
    else
      files[path] = false
    end
  end
  return files[path]
end

function Pandoc(doc)
  local here = spans(doc)
  return doc:walk({
    Link = function(el)
      if #el.content ~= 0 then return nil end
      local path, id = el.target:match("^([^#]*)#(.+)$")
      if not id then return nil end
      local found = path == "" and here or load(path)
      if found and found[id] then return found[id] end
    end,
  })
end
