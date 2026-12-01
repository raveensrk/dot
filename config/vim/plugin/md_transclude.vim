" md_transclude.vim - yank Markdown with its references expanded.
" Loads from the runtimepath. Hot reload: :source this file again.
"
" Define a text once as a Pandoc span:   [Battery lasts 6 hours.]{#battery}
" Refer to it with an empty link:        [](#battery)
" Yanking text that holds [](#battery) puts the span's text in the register
" in place of the reference. The buffer is never changed. An id with no span
" in the buffer stays as it is.
" Same syntax in Pandoc output: ~/dot/config/pandoc/filters/transclude.lua
"
" Settings (put in vimrc):
"   let g:mdtransclude_enabled = 0   " start disabled (default 1)
" Commands: :MdTranscludeEnable  :MdTranscludeDisable  :MdTranscludeToggle

let g:mdtransclude_enabled = get(g:, 'mdtransclude_enabled', 1)

" Text of the span [text]{#id} in the current buffer, or v:null. Brackets
" inside the text are balanced, so a span may hold links.
function! s:SpanText(id) abort
  let text = join(getline(1, '$'), "\n")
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

function! s:Expand(id, whole) abort
  let found = s:SpanText(a:id)
  return found is v:null ? a:whole : found
endfunction

" Lines with every [](#id) replaced by its span text.
function! MdTranscludeExpand(lines) abort
  let text = join(a:lines, "\n")
  let text = substitute(text, '\[\](#\([^)[:space:]]\+\))',
        \ '\=s:Expand(submatch(1), submatch(0))', 'g')
  return split(text, "\n", 1)
endfunction

function! s:OnYank() abort
  if !g:mdtransclude_enabled || &filetype !=# 'markdown'
        \ || v:event.operator !=# 'y'
    return
  endif
  let old = v:event.regcontents
  if match(old, '\[\](#') < 0
    return
  endif
  let new = MdTranscludeExpand(old)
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
