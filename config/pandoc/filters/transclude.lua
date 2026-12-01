-- transclude.lua - Pandoc Lua filter: text defined once, shown wherever referred.
--
-- Define a text once as a span:    [Battery lasts 6 hours.]{#battery}
-- Refer to it with an empty image: ![](#battery)
-- Output shows the span's text in place of each reference.
-- A span in another file:          ![](notes.md#battery)
-- The path is relative to the folder of the first input file (the current
-- folder for stdin), or absolute; %20 stands for a space.
-- Block targets, pasted whole by a reference in a paragraph of its own:
--   ::: {#tip}               a fenced div: the blocks inside it
--   ## Care {#care}          a heading: the section under it, without the
--                            heading, up to the next heading of the same or
--                            a higher level
-- A span wins over a div, a div over a heading; the first of each wins.
-- Pasted text is not expanded again.
-- A reference stays an empty image when the file or the target is not found,
-- or when a block target is referred to from inside a line of text, and a
-- warning names it; --fail-if-warnings turns that into a failure.
-- A heading id Pandoc makes up by itself (## Care -> #care) is a target too.
-- Left alone: an image with alt text, ![alt](#battery), a link, [](#battery),
-- and a path to a picture, ![](pic.svg#layer).
--
-- Run: pandoc main.md --lua-filter=transclude.lua
-- ~/dot/install.sh links this file into Pandoc's user data directory.
--
-- Metadata, for a caller that hands in a piece of a file on stdin:
--   -M transclude-here=FILE  read the targets of ![](#id) from FILE, not
--                            from the input
--   -M transclude-base=DIR   folder that relative paths start from
--   -M transclude-list=true  expand nothing; print one line per target of
--                            the input, in the order they appear: id, kind
--                            (span, div or head) and the start of its text,
--                            tab separated. Use with -t plain. Read with
--                            -f markdown-auto_identifiers to list only the
--                            ids that are written out.
-- The Vim plugin ~/dot/config/vim/plugin/md_transclude.vim runs this filter
-- that way on yank. Both are held to one sample by
-- ~/dot/tests/test_md_transclude.py.

local files = {} -- path -> targets, or false for an unreadable file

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

-- Every target in doc: spans { id -> inlines }, divs and heads { id -> blocks },
-- titles { id -> inlines of the heading }.
local function targets(doc)
  local found = { spans = {}, divs = {}, heads = {}, titles = {} }
  doc:walk({
    Span = function(el)
      if el.identifier ~= "" and not found.spans[el.identifier] then
        found.spans[el.identifier] = el.content
      end
    end,
    Div = function(el)
      if el.identifier ~= "" and not found.divs[el.identifier] then
        found.divs[el.identifier] = el.content
      end
    end,
    Blocks = function(blocks)
      for i, block in ipairs(blocks) do
        local id = block.t == "Header" and block.identifier or ""
        if id ~= "" and not found.heads[id] then
          local body = pandoc.Blocks({})
          for j = i + 1, #blocks do
            local next = blocks[j]
            if next.t == "Header" and next.level <= block.level then break end
            body:insert(next)
          end
          found.heads[id] = body
          found.titles[id] = block.content
        end
      end
    end,
  })
  return found
end

local base_dir = nil -- from -M transclude-base

local function base()
  if base_dir then return base_dir end
  local input = PANDOC_STATE.input_files[1]
  if not input or input == "-" then return "." end
  return pandoc.path.directory(input)
end

-- Targets of the Markdown file a reference names, or false.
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
      files[path] = targets(pandoc.read(text, "markdown"))
    else
      files[path] = false
    end
  end
  return files[path]
end

-- The string value of metadata key, taken out of doc; nil when not given.
local function option(doc, key)
  local value = doc.meta[key]
  doc.meta[key] = nil
  return value and pandoc.utils.stringify(value) or nil
end

-- content as one line of plain text, at most 80 characters.
local function preview(content, inline)
  local blocks = inline and { pandoc.Plain(content) } or content
  local text = pandoc.write(pandoc.Pandoc(blocks), "plain", { wrap_text = "wrap-none" })
  text = text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  return pandoc.text.sub(text, 1, 80)
end

-- A document that is the list of doc's targets, for -M transclude-list.
local function list(doc)
  local found = targets(doc)
  local rows, seen = {}, {}
  local function row(el)
    local id = el.identifier
    if id == "" or seen[id] then return nil end
    seen[id] = true
    local kind, text
    if found.spans[id] then
      kind, text = "span", preview(found.spans[id], true)
    elseif found.divs[id] then
      kind, text = "div", preview(found.divs[id])
    else
      kind = "head"
      text = preview(found.titles[id], true) .. ": " .. preview(found.heads[id])
    end
    rows[#rows + 1] = id .. "\t" .. kind .. "\t" .. text
  end
  doc:walk({ traverse = "topdown", Span = row, Div = row, Header = row })
  return pandoc.Pandoc({ pandoc.RawBlock("plain", table.concat(rows, "\n")) })
end

function Pandoc(doc)
  if option(doc, "transclude-list") then return list(doc) end
  base_dir = option(doc, "transclude-base")
  local here_file = option(doc, "transclude-here")
  local here = here_file and load(here_file) or targets(doc)

  -- What image el refers to: "inline" or "block", its content, and a name
  -- for warnings. Nothing when el is no reference or it cannot be resolved.
  local function resolve(el)
    if #el.caption ~= 0 then return nil end
    local path, id = el.src:match("^([^#]*)#(.+)$")
    if not id then return nil end
    local ext = path:match("%.(%w+)$")
    if ext and pictures[ext:lower()] then return nil end
    local found = path == "" and here or load(path)
    local name = "#" .. id .. " in " .. (path == "" and "this file" or path)
    if not found then
      warn("cannot read " .. path)
    elseif found.spans[id] then
      return "inline", found.spans[id], name
    elseif found.divs[id] or found.heads[id] then
      return "block", found.divs[id] or found.heads[id], name
    else
      warn("no target " .. name)
    end
  end

  return doc:walk({
    traverse = "topdown",
    -- A reference in a paragraph of its own. Always stops the walk here, so
    -- the image below it is not resolved, and warned about, a second time.
    Para = function(el)
      if #el.content ~= 1 or el.content[1].t ~= "Image" then return nil end
      local kind, content = resolve(el.content[1])
      if kind == "block" then return content, false end
      if kind == "inline" then return pandoc.Para(content), false end
      return nil, false
    end,
    Image = function(el)
      local kind, content, name = resolve(el)
      if kind == "inline" then return content, false end
      if kind == "block" then
        warn(name .. " is a block, the reference needs its own paragraph")
      end
    end,
  })
end
