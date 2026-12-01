-- transclude.lua - Pandoc Lua filter: text defined once, shown wherever referred.
--
-- Define a text once as a span:    [Battery lasts 6 hours.]{#battery}
-- Refer to it with an empty image: ![](#battery)
-- Output shows the span's text in place of each reference.
-- A span in another file:          ![](notes.md#battery)
-- The path is relative to the folder of the first input file (the current
-- folder for stdin), or absolute; %20 stands for a space.
-- A reference stays an empty image when the file or the span is not found,
-- and a warning names it; --fail-if-warnings turns that into a failure.
-- The first span with an id wins.
-- Left alone: an image with alt text, ![alt](#battery), a link, [](#battery),
-- and a path to a picture, ![](pic.svg#layer).
--
-- Run: pandoc main.md --lua-filter=transclude.lua
-- ~/dot/install.sh links this file into Pandoc's user data directory.
-- Same syntax on yank in Vim: ~/dot/config/vim/plugin/md_transclude.vim
-- Both are held to one sample by ~/dot/tests/test_md_transclude.py.

local files = {} -- path -> { id -> inlines }, or false for an unreadable file

local pictures = {
  svg = true, png = true, jpg = true, jpeg = true,
  gif = true, webp = true, pdf = true,
}

local function warn(message)
  message = "transclude: " .. message
  if pandoc.log and pandoc.log.warn then
    pandoc.log.warn(message)
  else
    io.stderr:write(message .. "\n")
  end
end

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
    Image = function(el)
      if #el.caption ~= 0 then return nil end
      local path, id = el.src:match("^([^#]*)#(.+)$")
      if not id then return nil end
      local ext = path:match("%.(%w+)$")
      if ext and pictures[ext:lower()] then return nil end
      local found = path == "" and here or load(path)
      if not found then
        warn("cannot read " .. path)
      elseif not found[id] then
        warn("no span #" .. id .. " in " .. (path == "" and "this file" or path))
      else
        return found[id]
      end
    end,
  })
end
