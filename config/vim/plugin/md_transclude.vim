" md_transclude.vim - yank Markdown with its references expanded.
" Loads from the runtimepath. Hot reload: :source this file again.
"
" Define a text once as a Pandoc span:   [Battery lasts 6 hours.]{#battery}
" Refer to it with an empty image:       ![](#battery)
" Yanking text that holds ![](#battery) puts the span's text in the register
" in place of the reference. The buffer is never changed.
" A span in another file:                ![](notes.md#battery)
" The path is relative to the folder of the file being edited, or absolute;
" %20 stands for a space. A file open in Vim is read from its buffer, unsaved
" edits included; any other is read from disk.
" Block targets, pasted whole by a reference in a paragraph of its own:
"   ::: {#tip}               a fenced div: the lines inside it
"   ## Care {#care}          a heading with a written id: the section under
"                            it, without the heading, up to the next heading
"                            of the same or a higher level
" A span wins over a div, a div over a heading. Heading ids Pandoc makes up
" by itself (## Care -> #care) are not known here; write the id.
" A reference stays as it is when the file or the target is not found, or
" when a block target is referred to from inside a line of text, and a popup
" names each one. The same lines are kept in g:mdtransclude_warnings until
" the next yank.
" Left alone: an image with alt text, ![alt](#battery), a link, [](#battery),
" and a path to a picture, ![](pic.svg#layer).
" Same syntax in Pandoc output: ~/dot/config/pandoc/filters/transclude.lua
" Both are held to one sample by ~/dot/tests/test_md_transclude.py.
"
" Settings (put in vimrc):
"   let g:mdtransclude_enabled = 0   " start disabled (default 1)
" Commands: :MdTranscludeEnable  :MdTranscludeDisable  :MdTranscludeToggle

let g:mdtransclude_enabled = get(g:, 'mdtransclude_enabled', 1)
let g:mdtransclude_warnings = []

let s:picture = '\c\.\(svg\|png\|jpe\=g\|gif\|webp\|pdf\)$'

" Lines of the file a reference names, or v:null. An empty path is the
" current buffer.
function! s:Lines(path) abort
  if empty(a:path)
    return getline(1, '$')
  endif
  let path = substitute(a:path, '%20', ' ', 'g')
  if path !~# '^/'
    let path = expand('%:p:h') . '/' . path
  endif
  let path = simplify(path)
  if bufloaded(path)
    return getbufline(path, 1, '$')
  endif
  return filereadable(path) ? readfile(path) : v:null
endfunction

" Text of the span [text]{#id} in lines, or v:null. Brackets inside the
" text are balanced, so a span may hold links.
function! s:SpanText(id, lines) abort
  let text = join(a:lines, "\n")
  let close = match(text, '\V]{#' . escape(a:id, '\') . '\%(\[ \t]\[^}]\*\)\=}')
  if close < 0
    return v:null
  endif
  let depth = 0
  let i = close
  while i >= 0
    if text[i] ==# ']'
      let depth += 1
    elseif text[i] ==# '['
      let depth -= 1
      if depth == 0
        return strpart(text, i + 1, close - i - 1)
      endif
    endif
    let i -= 1
  endwhile
  return v:null
endfunction

" 1 for each line inside a fenced code block, fences included, else 0.
function! s:InCode(lines) abort
  let flags = []
  let fence = ''
  for line in a:lines
    let f = matchstr(line, '^ \{0,3}\zs\(`\{3,}\|\~\{3,}\)')
    if !empty(fence)
      call add(flags, 1)
      if !empty(f) && f[0] ==# fence[0] && len(f) >= len(fence)
            \ && line =~# '^ \{0,3}[`~]\+\s*$'
        let fence = ''
      endif
    elseif !empty(f)
      let fence = f
      call add(flags, 1)
    else
      call add(flags, 0)
    endif
  endfor
  return flags
endfunction

" lines[first : last] without blank lines at either end.
function! s:Trim(lines, first, last) abort
  let [a, b] = [a:first, a:last]
  while a <= b && a:lines[a] =~# '^\s*$'
    let a += 1
  endwhile
  while b >= a && a:lines[b] =~# '^\s*$'
    let b -= 1
  endwhile
  return a > b ? '' : join(a:lines[a : b], "\n")
endfunction

" Text inside the fenced div with #id, else of the section under the heading
" with #id, or v:null. Fenced code blocks are skipped.
function! s:BlockText(id, lines) abort
  let attr = '{\%(\[^}]\*\s\)\=#' . escape(a:id, '\') . '\%(\s\[^}]\*\)\=}\s\*'
  let div = '\V\^:\{3,}\s\*' . attr . ':\*\s\*\$'
  let head = '\V\^#\{1,6}\s\.\*' . attr . '\$'
  let code = s:InCode(a:lines)
  let n = len(a:lines)
  for i in range(n)
    if code[i] || a:lines[i] !~# div
      continue
    endif
    let depth = 1
    let j = i + 1
    while j < n
      if !code[j] && a:lines[j] =~# '^:\{3,}\s*$'
        let depth -= 1
        if depth == 0
          break
        endif
      elseif !code[j] && a:lines[j] =~# '^:\{3,}\s*\S'
        let depth += 1
      endif
      let j += 1
    endwhile
    return s:Trim(a:lines, i + 1, j - 1)
  endfor
  for i in range(n)
    if code[i] || a:lines[i] !~# head
      continue
    endif
    let stop = '^#\{1,' . len(matchstr(a:lines[i], '^#\+')) . '}\%(\s\|$\)'
    let j = i + 1
    while j < n && (code[j] || a:lines[j] !~# stop)
      let j += 1
    endwhile
    return s:Trim(a:lines, i + 1, j - 1)
  endfor
  return v:null
endfunction

" alone: the reference has a paragraph of its own, so a block may replace it.
function! s:Expand(path, id, whole, alone) abort
  if a:path =~# s:picture
    return a:whole
  endif
  let lines = s:Lines(a:path)
  if lines is v:null
    call add(g:mdtransclude_warnings, 'transclude: cannot read ' . a:path)
    return a:whole
  endif
  let where = empty(a:path) ? 'this file' : a:path
  let found = s:SpanText(a:id, lines)
  if found isnot v:null
    return found
  endif
  let found = s:BlockText(a:id, lines)
  if found is v:null
    call add(g:mdtransclude_warnings,
          \ 'transclude: no target #' . a:id . ' in ' . where)
    return a:whole
  endif
  if !a:alone
    call add(g:mdtransclude_warnings, 'transclude: #' . a:id . ' in ' . where
          \ . ' is a block, the reference needs its own paragraph')
    return a:whole
  endif
  return found
endfunction

let s:ref = '!\[\](\([^)#[:space:]]*\)#\([^)[:space:]]\+\))'

" Lines with every ![](#id) and ![](path#id) replaced by its target's text.
" start is the buffer line of lines[0], used to see whether a reference has
" a paragraph of its own; 0 or left out judges from lines alone.
function! MdTranscludeExpand(lines, ...) abort
  let start = a:0 ? a:1 : 0
  let out = []
  let last = len(a:lines) - 1
  for i in range(len(a:lines))
    if start > 0
      let n = start + i
      let [before, line, after] = [getline(n - 1), getline(n), getline(n + 1)]
    else
      let before = i > 0 ? a:lines[i - 1] : ''
      let line = a:lines[i]
      let after = i < last ? a:lines[i + 1] : ''
    endif
    let s:alone = line =~# '^ \{0,3}' . s:ref . '\s*$'
          \ && before =~# '^\s*$' && after =~# '^\s*$'
    call add(out, substitute(a:lines[i], s:ref,
          \ '\=s:Expand(submatch(1), submatch(2), submatch(0), s:alone)', 'g'))
  endfor
  return split(join(out, "\n"), "\n", 1)
endfunction

function! s:Warn() abort
  if empty(g:mdtransclude_warnings) || !has('popupwin')
    return
  endif
  silent! call popup_create(g:mdtransclude_warnings, #{
        \ pos: 'topright',
        \ line: 1,
        \ col: &columns,
        \ time: 5000,
        \ highlight: 'WarningMsg',
        \ border: [],
        \ padding: [0, 1, 0, 1],
        \ })
endfunction

function! s:OnYank() abort
  if !g:mdtransclude_enabled || &filetype !=# 'markdown'
        \ || v:event.operator !=# 'y'
    return
  endif
  let old = v:event.regcontents
  if match(old, '!\[\]([^)]*#') < 0
    return
  endif
  let g:mdtransclude_warnings = []
  let new = MdTranscludeExpand(old, line("'["))
  call s:Warn()
  if new ==# old
    return
  endif
  let regs = empty(v:event.regname) ? ['"', '0'] : [v:event.regname]
  if empty(v:event.regname) && has('clipboard')
    if &clipboard =~# 'unnamedplus'
      call add(regs, '+')
    endif
    if &clipboard =~# 'unnamed\%(plus\)\@!'
      call add(regs, '*')
    endif
  endif
  for reg in regs
    call setreg(reg, new, v:event.regtype)
  endfor
endfunction

augroup md_transclude
  autocmd!
  autocmd TextYankPost * call s:OnYank()
augroup END

command! MdTranscludeEnable  let g:mdtransclude_enabled = 1
command! MdTranscludeDisable let g:mdtransclude_enabled = 0
command! MdTranscludeToggle
      \ let g:mdtransclude_enabled = !g:mdtransclude_enabled
