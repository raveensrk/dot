" md_transclude.vim - yank Markdown with its references expanded.
" Loads from the runtimepath. Hot reload: :source this file again.
"
" Define a text once as a Pandoc span:   [Battery lasts 6 hours.]{#battery}
" Refer to it with an empty image:       ![](#battery)
" Yanking text that holds ![](#battery) puts the span's text in the register
" in place of the reference. The buffer is never changed.
" A span in another file:                ![](notes.md#battery)
" A fenced div, ::: {#tip}, or a heading's section, ## Care {#care}, is
" pasted whole by a reference in a paragraph of its own.
"
" Pandoc does the work: each reference is handed to
" ~/dot/config/pandoc/filters/transclude.lua, which holds the rules - what a
" target is, how a path is read, what is left alone. This file only finds
" the references in the yanked text and puts Pandoc's answer in their place.
" So the pasted text is Pandoc's writing of the target, not its source
" letter for letter: a table comes back realigned, "*" bullets as "-".
" The rest of the yanked text is untouched.
" The current buffer is read as it is, unsaved edits included; any other
" file is read from disk.
" A reference Pandoc warns about stays as it is, and a popup shows the
" warnings. The same lines are kept in g:mdtransclude_warnings until the
" next yank.
" Needs pandoc on PATH. One pandoc run per different reference in the yank.
" Both tools are held to one sample by ~/dot/tests/test_md_transclude.py.
"
" Create an id for the selection - <leader>mc in visual mode:
"   v, inside a paragraph:  the text becomes a span   [text]{#3}
"   V, whole lines:         the lines become a div    ::: {#3} ... :::
"   CTRL-V, a block:        a span on one line, a div over several lines
" The id is a number: the highest number id written in the file plus one.
" The reference ![](#3) goes into the unnamed register, ready for p.
" A selection that is already a span or a div with an id is left as it is and
" its reference goes into the register.
" :[range]MdTranscludeCreate does the same for whole lines.
"
" Pick a target and insert it - <leader>ml, or CTRL-X CTRL-T while typing
" (in place of thesaurus completion), or :MdTranscludeList:
" fzf lists every span, div and heading of this file that has a written id,
" with its kind and the start of its text. Enter inserts the reference at the
" cursor; CTRL-T inserts the target's text itself, a copy. A div or a heading
" goes into a paragraph of its own below the paragraph the cursor is in, or
" onto the cursor line when that is blank. Needs the fzf plugin.
" The keys are set in Markdown buffers only.
"
" Settings (put in vimrc):
"   let g:mdtransclude_enabled = 0   " yank starts disabled (default 1)
"   let g:mdtransclude_filter = '/path/to/transclude.lua'
" Commands: :MdTranscludeEnable  :MdTranscludeDisable  :MdTranscludeToggle
"           :MdTranscludeCreate  :MdTranscludeList

let g:mdtransclude_enabled = get(g:, 'mdtransclude_enabled', 1)
let g:mdtransclude_filter = get(g:, 'mdtransclude_filter',
      \ expand('<sfile>:p:h:h:h') . '/pandoc/filters/transclude.lua')
let g:mdtransclude_warnings = []

let s:ref = '!\[\]([^)#[:space:]]*#[^)[:space:]]\+)'
" Put before a reference that sits inside a line, so Pandoc sees it inside a
" paragraph and not as a paragraph of its own; cut from the answer after.
let s:mark = 'MDTRANSCLUDEMARK'

" Pandoc's text for reference whole, or whole itself when Pandoc warns.
" alone: the reference has a paragraph of its own.
function! s:Resolve(whole, alone) abort
  let key = a:alone . a:whole
  if !has_key(s:cache, key)
    let out = system(s:cmd, (a:alone ? '' : s:mark . ' ') . a:whole . "\n")
    let failed = v:shell_error
    let errors = filereadable(s:err) ? readfile(s:err) : []
    let warned = map(filter(copy(errors), 'v:val =~# "transclude: "'),
          \ 'matchstr(v:val, "transclude: .*")')
    if failed && empty(warned)
      let warned = ['transclude: pandoc failed: ' . get(errors, 0, '')]
    endif
    let text = substitute(out, '\n\+$', '', '')
    if !a:alone
      let text = substitute(text, '^' . s:mark . ' \=', '', '')
    endif
    let s:cache[key] = [empty(warned) ? text : a:whole, warned]
  endif
  let [text, warned] = s:cache[key]
  call extend(g:mdtransclude_warnings, warned)
  return text
endfunction

" Lines with every ![](#id) and ![](path#id) replaced by its target's text.
" start is the buffer line of lines[0], used to see whether a reference has
" a paragraph of its own; 0 or left out judges from lines alone.
function! MdTranscludeExpand(lines, ...) abort
  if !executable('pandoc')
    call add(g:mdtransclude_warnings, 'transclude: pandoc not found')
    return a:lines
  endif
  if !filereadable(g:mdtransclude_filter)
    call add(g:mdtransclude_warnings,
          \ 'transclude: cannot read ' . g:mdtransclude_filter)
    return a:lines
  endif
  let start = a:0 ? a:1 : 0
  let here = tempname()
  let s:err = tempname()
  let s:cache = {}
  call writefile(getline(1, '$'), here)
  let s:cmd = 'pandoc -f markdown -t markdown --wrap=preserve'
        \ . ' --lua-filter=' . shellescape(g:mdtransclude_filter)
        \ . ' -M transclude-here=' . shellescape(here)
        \ . ' -M transclude-base=' . shellescape(expand('%:p:h'))
        \ . ' 2>' . shellescape(s:err)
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
          \ '\=s:Resolve(submatch(0), s:alone)', 'g'))
  endfor
  call delete(here)
  call delete(s:err)
  return split(join(out, "\n"), "\n", 1)
endfunction

function! s:Popup(lines, highlight) abort
  if empty(a:lines) || !has('popupwin')
    return
  endif
  silent! call popup_create(a:lines, #{
        \ pos: 'topright',
        \ line: 1,
        \ col: &columns,
        \ time: 5000,
        \ highlight: a:highlight,
        \ border: [],
        \ padding: [0, 1, 0, 1],
        \ })
endfunction

function! s:Warn() abort
  call s:Popup(g:mdtransclude_warnings, 'WarningMsg')
endfunction

" Says msg in a popup and keeps it in g:mdtransclude_message.
function! s:Say(msg, ...) abort
  let g:mdtransclude_message = a:msg
  call s:Popup([a:msg], a:0 ? a:1 : 'MoreMsg')
endfunction

" ---- create an id for the selection ----

" Matches an attribute block that holds an id; the match itself is the id.
let s:idattr = '{\%([^}]*\s\)\=#\zs[^ \t}]\+\ze\%(\s[^}]*\)\=}'

" The highest number id written in the buffer, plus one.
function! s:NextId() abort
  let top = 0
  for line in getline(1, '$')
    let at = 0
    while 1
      let [id, from, to] = matchstrpos(line, s:idattr, at)
      if from < 0
        break
      endif
      if id =~# '^\d\+$'
        let top = max([top, str2nr(id)])
      endif
      let at = to
    endwhile
  endfor
  return top + 1
endfunction

" Lines first to last become a div. Returns [id, created].
function! s:CreateDiv(first, last) abort
  let open = '^:\{3,}\s*' . s:idattr . '\s*:*\s*$'
  let close = '^:\{3,}\s*$'
  if a:last > a:first && getline(a:first) =~# open && getline(a:last) =~# close
    return [matchstr(getline(a:first), open), 0]
  endif
  if a:first > 1 && getline(a:first - 1) =~# open
        \ && getline(a:last + 1) =~# close
    return [matchstr(getline(a:first - 1), open), 0]
  endif
  let id = s:NextId()
  let below = a:last < line('$') && getline(a:last + 1) !~# '^\s*$'
  let above = a:first > 1 && getline(a:first - 1) !~# '^\s*$'
  call append(a:last, [':::'] + (below ? [''] : []))
  call append(a:first - 1, (above ? [''] : []) + ['::: {#' . id . '}'])
  return [id, 1]
endfunction

" The text from byte column c1 of line l1 to the character at byte column c2
" of line l2 becomes a span. Returns [id, created], or [] when refused.
function! s:CreateSpan(l1, c1, l2, c2) abort
  if match(getline(a:l1, a:l2), '^\s*$') >= 0
    call s:Say('transclude: blank line in the selection, select whole lines with V',
          \ 'WarningMsg')
    return []
  endif
  let last = getline(a:l2)
  let to = min([a:c2 - 1, len(last)])
  let to += len(matchstr(last, '.', to))
  let from = a:c1 - 1
  let tail = strpart(last, to)
  if strpart(getline(a:l1), 0, from) =~# '\[$' && tail =~# '^\]' . s:idattr
    return [matchstr(tail, '^\]' . s:idattr), 0]
  endif
  if a:l1 == a:l2
    let inside = '^\[.*\]' . s:idattr . '$'
    let text = strpart(last, from, to - from)
    if text =~# inside
      return [matchstr(text, inside), 0]
    endif
  endif
  let id = s:NextId()
  call setline(a:l2, strpart(last, 0, to) . ']{#' . id . '}' . tail)
  let first = getline(a:l1)
  call setline(a:l1, strpart(first, 0, from) . '[' . strpart(first, from))
  return [id, 1]
endfunction

" Gives the last visual selection an id. mode is visualmode(). A block
" selection (CTRL-V) counts as v on one line and as V over several.
function! MdTranscludeCreate(mode) abort
  let [l1, c1] = getpos("'<")[1:2]
  let [l2, c2] = getpos("'>")[1:2]
  let mode = a:mode ==# "\<C-v>" ? (l1 == l2 ? 'v' : 'V') : a:mode
  if mode ==# 'V'
    let made = s:CreateDiv(l1, l2)
  elseif mode ==# 'v'
    let made = s:CreateSpan(l1, min([c1, c2]), l2, max([c1, c2]))
  else
    call s:Say('transclude: nothing selected', 'WarningMsg')
    return
  endif
  if empty(made)
    return
  endif
  call setreg('"', '![](#' . made[0] . ')', mode)
  call s:Say('transclude: ' . (made[1] ? 'created' : 'already') . ' #' . made[0])
endfunction

function! s:CreateLines(first, last) abort
  call setpos("'<", [0, a:first, 1, 0])
  call setpos("'>", [0, a:last, 1, 0])
  call MdTranscludeCreate('V')
endfunction

" ---- pick a target and insert it ----

" One line per target of this buffer with a written id: #id, kind, text.
function! MdTranscludeRows() abort
  if !executable('pandoc') || !filereadable(g:mdtransclude_filter)
    return []
  endif
  let out = systemlist('pandoc -f markdown-auto_identifiers -t plain'
        \ . ' --lua-filter=' . shellescape(g:mdtransclude_filter)
        \ . ' -M transclude-list=true 2>/dev/null', getline(1, '$'))
  let rows = filter(map(out, 'split(v:val, "\t", 1)'), 'len(v:val) == 3')
  let width = max(map(copy(rows), 'strwidth(v:val[0])'))
  return map(rows, '"#" . v:val[0] . repeat(" ", width - strwidth(v:val[0]))'
        \ . ' . "  " . v:val[1] . repeat(" ", 4 - len(v:val[1]))'
        \ . ' . "  " . v:val[2]')
endfunction

" text goes in before byte column s:at[1] of line s:at[0].
function! s:PutInline(text) abort
  let [l, c, insert] = s:at
  let line = getline(l)
  let after = strpart(line, c - 1)
  let new = split(strpart(line, 0, c - 1) . a:text, "\n", 1)
  let end = l + len(new) - 1
  let col = len(new[-1])
  let new[-1] .= after
  call setline(l, new[0])
  call append(l, new[1:])
  if !insert
    call cursor(end, max([col, 1]))
  elseif empty(after)
    call cursor(end, col)
    call feedkeys('A', 'n')
  else
    call cursor(end, col + 1)
    call feedkeys('i', 'n')
  endif
endfunction

" lines get a paragraph of their own: on line s:at[0] when it is blank,
" else below the paragraph that line is in.
function! s:PutBlock(lines) abort
  let l = s:at[0]
  if getline(l) =~# '^\s*$'
    call setline(l, a:lines[0])
    call append(l, a:lines[1:])
    let end = l + len(a:lines) - 1
    if end < line('$') && getline(end + 1) !~# '^\s*$'
      call append(end, '')
    endif
    if l > 1 && getline(l - 1) !~# '^\s*$'
      call append(l - 1, '')
      let end += 1
    endif
  else
    let para = l
    while para < line('$') && getline(para + 1) !~# '^\s*$'
      let para += 1
    endwhile
    call append(para, [''] + a:lines)
    let end = para + 1 + len(a:lines)
  endif
  call cursor(end, 1)
  if s:at[2]
    call feedkeys('A', 'n')
  endif
endfunction

" Inserts the target of row, a line of MdTranscludeRows(): its reference, or
" its text when key is ctrl-t. The third argument, [line, byte column,
" insert mode], says where; left out, it is where :MdTranscludeList started.
function! MdTranscludePick(key, row, ...) abort
  if a:0
    let s:at = a:1
  endif
  let id = matchstr(a:row, '^#\zs\S\+')
  if empty(id)
    return
  endif
  let block = a:row =~# '^#\S\+\s\+\(div\|head\)\>'
  let text = '![](#' . id . ')'
  if a:key ==# 'ctrl-t'
    let g:mdtransclude_warnings = []
    let text = join(MdTranscludeExpand([text]), "\n")
    call s:Warn()
  endif
  if block
    call s:PutBlock(split(text, "\n", 1))
  else
    call s:PutInline(text)
  endif
endfunction

function! s:Sink(lines) abort
  if len(a:lines) >= 2
    call MdTranscludePick(a:lines[0], a:lines[1])
  endif
endfunction

" insert: started from insert mode, so go back to it after the pick. That is
" done with typed keys: fzf leaves insert mode after the pick function ends.
function! s:List(insert) abort
  if !executable('pandoc')
    return s:Say('transclude: pandoc not found', 'WarningMsg')
  endif
  if !exists('*fzf#run')
    return s:Say('transclude: fzf plugin not found', 'WarningMsg')
  endif
  let rows = MdTranscludeRows()
  if empty(rows)
    return s:Say('transclude: no written ids in this file', 'WarningMsg')
  endif
  let s:at = [line('.'), col('.'), a:insert]
  call fzf#run(fzf#wrap({
        \ 'source': rows,
        \ 'sink*': function('s:Sink'),
        \ 'options': ['--expect=ctrl-t', '--no-multi', '--prompt=transclude> ',
        \   '--header=Enter: reference   CTRL-T: text'],
        \ }))
endfunction

function! s:Maps() abort
  xnoremap <buffer> <silent> <leader>mc
        \ :<C-u>call MdTranscludeCreate(visualmode())<CR>
  nnoremap <buffer> <silent> <leader>ml :<C-u>call <SID>List(0)<CR>
  inoremap <buffer> <silent> <C-x><C-t> <Cmd>call <SID>List(1)<CR>
endfunction

function! s:OnYank() abort
  if !g:mdtransclude_enabled || &filetype !=# 'markdown'
        \ || v:event.operator !=# 'y'
    return
  endif
  let old = v:event.regcontents
  if match(old, s:ref) < 0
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
  autocmd FileType markdown call s:Maps()
augroup END
if &filetype ==# 'markdown'
  call s:Maps()
endif

command! MdTranscludeEnable  let g:mdtransclude_enabled = 1
command! MdTranscludeDisable let g:mdtransclude_enabled = 0
command! MdTranscludeToggle
      \ let g:mdtransclude_enabled = !g:mdtransclude_enabled
command! -range MdTranscludeCreate call s:CreateLines(<line1>, <line2>)
command! MdTranscludeList call s:List(0)
