let g:vim_markdown_folding_disabled = 1
let g:vim_markdown_borderless_table = 0
" let g:vim_markdown_folding_level = 2
let g:vim_markdown_conceal_code_blocks = 0
let g:vim_markdown_auto_insert_bullets = 0
let g:vim_markdown_new_list_item_indent = 0
" Conceal draws fancy bullets and rules (after/syntax/markdown.vim); the
" cursor line shows the raw text.
setlocal conceallevel=2
setlocal concealcursor=
setlocal wrap
setlocal spell

" silent autocmd BufRead resume*.md let b:vim_markdown_folding_disabled=0
let b:surround_49 = "```\r```" " Number 1 Key


" - [x] done items are styled in after/syntax/markdown.vim (☑, struck text).
autocmd BufEnter *.md syntax match Removed   /^-\ \[o\].*/
highlight! link htmlBold htmlH1
highlight! link htmlItalic Question


" syntax match vimNumber /.*Medication.*/

function! s:Msg(msg)
	call popup_create(a:msg, #{
				\ pos: "topright",
				\ minwidth: 20,
				\ time: 3000,
				\ highlight: 'SpecialKey',
				\ border: [],
				\ padding: [0,1,0,1],
				\ moved: "any",
				\ })
endfunction
function! s:MsgFail(msg_fail)
	call popup_create(a:msg_fail, #{
				\ pos: "topright",
				\ minwidth: 20,
				\ time: 3000,
				\ highlight: 'SpellBad',
				\ border: [],
				\ padding: [0,1,0,1],
				\ moved: "any",
				\ })
endfunction

function! ToggleCheckBox(line1,line2)
	try
		execute a:line1 . "," . a:line2 . 's/\[ \]/\[x\]/'
		call s:Msg("Toggled Checkbox...")
	catch /^Vim\%((\a\+)\)\=:E486:/
		try
			execute a:line1 . "," . a:line2 . 's/\[x\]/\[o\]/'
			call s:Msg("Toggled Checkbox...")
		catch
			try
				execute a:line1 . "," . a:line2 . 's/\[o\]/\[ \]/'
			catch
				call s:MsgFail("Unable to Toggle Checkbox...")
			endtry
		endtry
	endtry
endfunction

command! -range ToggleCheckBox call ToggleCheckBox(<line1>,<line2>)
nnoremap <buffer> <CR> :ToggleCheckBox<CR>
xnoremap <buffer> <CR> :ToggleCheckBox<CR>

function! IncrementHeading()
	try
		s/^#/##/
		call s:Msg("Incremented Heading")
	catch
		try
			s/^/# /
			call s:Msg("Incremented Heading")
		catch
			call s:MsgFail("Unable to increment heading...")
		endtry
	endtry
endfunction

command! IncrementHeading call IncrementHeading()
nnoremap <buffer> g<right> :IncrementHeading<CR>


function! DecrementHeading()
	try
		s/^##/#/
		call s:Msg("Decremented Heading")
	catch
		try
			s/^# //
		catch
			call s:MsgFail("Unable to decrement heading...")
		endtry
	endtry
endfunction

command! DecrementHeading call DecrementHeading()
nnoremap <buffer> g<left> :DecrementHeading<CR>


let _ =<< trim eval END
	- [X] Test 1
	- [X] Test 2
	-  ] Test 3
	# Heading
	### Heading 2
END

function! SortThisParagraph() abort
	execute "normal! vip:!sort\<cr>"
endfunction
command! SortThisParagraph call SortThisParagraph()
nnoremap <buffer> g<CR> :SortThisParagraph<CR>
nmap <buffer> gX yi`:"<CR>

function! s:QuoteThis()
	try
		s/^> //
		call s:Msg("Unquoted the line")
	catch
		try
			s/^/> /
			call s:Msg("Quoted the line")
		catch
			call s:MsgFail("Unable to quote line")
		endtry
	endtry
endfunction

command! QuoteThis call s:QuoteThis()
nnoremap <buffer> g> :QuoteThis<CR>
" ge: open the link under the cursor. vim-markdown's own ge knows [text](file)
" only: on [text][id] it loops forever, and it takes %20 literally. Those two are
" handled here, and everything else is passed on to it. The guard is needed
" because opening a note sources this file while FollowLink() still runs.
if !exists('*s:FollowLink')
	" The part of TEXT under byte column COL that matches PAT, as matchlist().
	function! s:MatchAt(text, pat, col) abort
		let l:from = 0
		while 1
			let l:start = match(a:text, a:pat, l:from)
			if l:start < 0 || l:start >= a:col
				return []
			endif
			let l:found = matchlist(a:text, a:pat, l:start)
			let l:from = l:start + strlen(l:found[0])
			if a:col <= l:from
				return l:found
			endif
		endwhile
	endfunction

	" The target of the '[id]: target' line for ID, or empty.
	function! s:LinkDef(id) abort
		for l:line in getline(1, '$')
			let l:def = matchlist(l:line, s:def_pat)
			if !empty(l:def) && l:def[1] ==? a:id
				return l:def[2]
			endif
		endfor
		return ''
	endfunction

	" The readable file TARGET names, seen from this file's folder, or empty.
	function! s:LinkFile(target) abort
		let l:path = substitute(a:target, '^<\(.*\)>$', '\1', '')
		let l:bare = substitute(l:path, '#.*$', '', '')
		for l:try in [l:path, l:bare]
			let l:decoded = substitute(l:try, '%\(\x\x\)', '\=eval(''"\x'' . submatch(1) . ''"'')', 'g')
			for l:name in [l:try, l:decoded]
				let l:file = l:name =~# '^[/~]' ? expand(fnameescape(l:name)) : expand('%:p:h') . '/' . l:name
				if l:name !=# '' && filereadable(l:file)
					return l:file
				endif
			endfor
		endfor
		return ''
	endfunction

	function! s:FollowLink() abort
		let l:line = getline('.')
		let l:def = matchlist(l:line, s:def_pat)
		let l:ref = s:MatchAt(l:line, '\[\([^][]\+\)\]\[\([^][]*\)\]', col('.'))
		let l:inline = s:MatchAt(l:line, '\[[^][]*\](\([^()]*\))', col('.'))
		if !empty(l:def)
			let l:target = l:def[2]
		elseif !empty(l:ref)
			let l:id = l:ref[2] ==# '' ? l:ref[1] : l:ref[2]
			let l:target = s:LinkDef(l:id)
			if l:target ==# ''
				call s:MsgFail('No [' . l:id . ']: line in this file')
				return
			endif
		else
			let l:target = empty(l:inline) ? '' : l:inline[1]
		endif

		let l:file = l:target =~# '%\x\x' || empty(l:inline) ? s:LinkFile(l:target) : ''
		if l:file !=# ''
			execute 'edit' fnameescape(fnamemodify(l:file, ':.'))
		elseif !empty(l:def) || !empty(l:ref)
			call s:MsgFail('Not a file here: ' . l:target)
		else
			execute "normal \<Plug>MarkdownPluginGe"
		endif
	endfunction
endif
" [id]: target, with an optional "title" after it.
let s:def_pat = '^ \{0,3}\[\([^]]\+\)\]:\s*\(<[^>]*>\|.\{-}\)\%(\s\+"[^"]*"\)\?\s*$'
" Mapping the plugin's <Plug> name here also stops it from taking ge back.
nmap <buffer> <Plug>MarkdownPluginGe <Plug>Markdown_EditUrlUnderCursor
nnoremap <buffer> <silent> ge :call <SID>FollowLink()<CR>
" autocmd FileType markdown set foldexpr=NestedMarkdownFolds()
