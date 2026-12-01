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
" Settings (put in vimrc):
"   let g:mdtransclude_enabled = 0   " start disabled (default 1)
"   let g:mdtransclude_filter = '/path/to/transclude.lua'
" Commands: :MdTranscludeEnable  :MdTranscludeDisable  :MdTranscludeToggle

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
augroup END

command! MdTranscludeEnable  let g:mdtransclude_enabled = 1
command! MdTranscludeDisable let g:mdtransclude_enabled = 0
command! MdTranscludeToggle
      \ let g:mdtransclude_enabled = !g:mdtransclude_enabled
