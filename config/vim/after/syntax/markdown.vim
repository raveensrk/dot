" Rainbow-colored Markdown headings (H1..H6).
"
" Covers both the built-in markdown syntax (markdownH1..H6) and the
" preservim/vim-markdown plugin (which highlights headings via htmlH1..H6).
" This file lives under ~/dot/config/vim/after, so it runs after the main
" syntax has defined those groups.

function! s:RainbowHeadings() abort
	" VIBGYOR, brightened so bold reads on the tint. H1..H6 : [gui hex, cterm 256]
	let l:colors = {
		\ 1: ['#c39bff', 183],
		\ 2: ['#9d8cff', 141],
		\ 3: ['#7fb0ff', 111],
		\ 4: ['#66e066', 77],
		\ 5: ['#ffe14d', 221],
		\ 6: ['#ffad4d', 215],
		\ }
	for [l:level, l:pair] in items(l:colors)
		let [l:gui, l:cterm] = l:pair
		for l:group in ['markdownH' . l:level, 'htmlH' . l:level]
			execute 'highlight ' . l:group
				\ . ' cterm=bold,underline gui=bold,underline'
				\ . ' ctermfg=' . l:cterm
				\ . ' guifg=' . l:gui
		endfor
	endfor
endfunction

" Per-character rainbow coloring of the word "rainbow" (case-insensitive,
" matched as a substring). Its 7 letters map to the 7 VIBGYOR colors.
function! s:RainbowWordColors() abort
	" letter position 1..7 (r,a,i,n,b,o,w) : [gui hex, cterm 256]
	let l:colors = {
		\ 1: ['#a05cff', 135],
		\ 2: ['#6a5acd', 62],
		\ 3: ['#4d88ff', 69],
		\ 4: ['#33cc33', 70],
		\ 5: ['#ffd700', 220],
		\ 6: ['#ff8c00', 208],
		\ 7: ['#ff5555', 203],
		\ }
	for [l:pos, l:pair] in items(l:colors)
		let [l:gui, l:cterm] = l:pair
		execute 'highlight RainbowWord' . l:pos
			\ . ' cterm=bold gui=bold'
			\ . ' ctermfg=' . l:cterm
			\ . ' guifg=' . l:gui
	endfor
endfunction

" Each match is one zero-width-anchored letter, so the 7 tile "rainbow"
" without overlap. \c = case-insensitive; containedin=ALL so it shows even
" inside headings, list items, emphasis and code spans.
syntax match RainbowWord1 /\cr\%(ainbow\)\@=/          containedin=ALL
syntax match RainbowWord2 /\c\%(r\)\@<=a\%(inbow\)\@=/ containedin=ALL
syntax match RainbowWord3 /\c\%(ra\)\@<=i\%(nbow\)\@=/ containedin=ALL
syntax match RainbowWord4 /\c\%(rai\)\@<=n\%(bow\)\@=/ containedin=ALL
syntax match RainbowWord5 /\c\%(rain\)\@<=b\%(ow\)\@=/ containedin=ALL
syntax match RainbowWord6 /\c\%(rainb\)\@<=o\%(w\)\@=/ containedin=ALL
syntax match RainbowWord7 /\c\%(rainbo\)\@<=w/         containedin=ALL

call s:RainbowHeadings()
call s:RainbowWordColors()

" Re-apply after any :colorscheme, which otherwise clears these overrides.
augroup MarkdownRainbowHeadings
	autocmd!
	autocmd ColorScheme * call s:RainbowHeadings()
	autocmd ColorScheme * call s:RainbowWordColors()
augroup END

" Horizontal rules (---, ***, ___) drawn as a ─ line in the Conceal color
" (bold blue, shared with the bullets). Reuses the
" rule group of vim-markdown (mkdRule) or the built-in syntax (markdownRule),
" which already skip setext H2 underlines and frontmatter fences. Each
" character is concealed separately, so the rule is as wide as the source;
" the cursor line shows the raw text (concealcursor empty).
syntax match MarkdownRuleChar /[-*_]/ contained containedin=mkdRule,markdownRule conceal cchar=─

function! s:RuleColors() abort
	highlight Conceal cterm=bold ctermfg=69 ctermbg=NONE gui=bold guifg=#4d88ff guibg=NONE
endfunction
call s:RuleColors()
augroup MarkdownRuleColors
	autocmd!
	autocmd ColorScheme * call s:RuleColors()
augroup END

" Fancy list bullets: -, * or + drawn as ● ◉ ■ ◆ by depth, 4 spaces a level
" (docs/rules/markdown.md in agent1), cycling after 4 levels, one color each.
" Conceal draws in one color only, so the marker is hidden (no cchar) and a
" colored virtual-text symbol takes its cell. The file keeps plain `- `.
let s:bullets = [['●', 69], ['◉', 70], ['■', 220], ['◆', 208]]
for s:depth in range(8)
	execute 'syntax match MarkdownBullet'
		\ . ' /\%(^ \{' . (4 * s:depth) . '}\)\@<=[-*+]\ze\s/'
		\ . ' contained containedin=mkdListItem,markdownListMarker conceal'
endfor
" Numbered items (style C): the number in its depth's bullet colour, its dot
" dimmed. Task items: - [ ] drawn as ☐ and - [x] as a green ☑ (the box hidden,
" the symbol in the bullet's cell), and a done item's text dimmed and struck.
for s:depth in range(8)
	execute 'syntax match MarkdownNum' . (s:depth % len(s:bullets))
		\ . ' /\%(^ \{' . (4 * s:depth) . '}\)\@<=\d\+\ze[.)]\s/'
		\ . ' contained containedin=mkdListItem,markdownListMarker,markdownOrderedListMarker'
endfor
syntax match MarkdownNumDot /\%(^ *\d\+\)\@<=[.)]\ze\s/ contained
	\ containedin=mkdListItem,markdownListMarker,markdownOrderedListMarker
syntax match MarkdownTaskBox /\%(^ *[-*+]\s\)\@<=\[[ xX]\]\s/ contained
	\ containedin=mkdListItemLine,mkdListItemCheckbox conceal
syntax match MarkdownTaskDone /\%(^ *[-*+]\s\[[xX]\]\s\)\@<=.*/ contained
	\ containedin=mkdListItemLine

" The marker stays hidden on the cursor line in Normal and Visual mode, or it
" would show beside its symbol. In Insert mode the cursor line shows the raw
" `- ` and gets no symbol: with both, the cursor lands one cell short.
setlocal concealcursor=nvc

function! s:BulletColors() abort
	for l:i in range(len(s:bullets))
		execute 'highlight MarkdownBulletSym' . l:i
			\ . ' cterm=bold ctermfg=' . s:bullets[l:i][1] . ' gui=bold'
		execute 'highlight MarkdownNum' . l:i
			\ . ' cterm=bold ctermfg=' . s:bullets[l:i][1] . ' gui=bold'
		if empty(prop_type_get('MarkdownBulletSym' . l:i))
			call prop_type_add('MarkdownBulletSym' . l:i,
				\ {'highlight': 'MarkdownBulletSym' . l:i})
		endif
	endfor
	highlight MarkdownNumDot ctermfg=240 guifg=#585858
	highlight MarkdownTaskDone cterm=strikethrough gui=strikethrough ctermfg=242 guifg=#6c6c6c
	highlight MarkdownTaskTodo cterm=bold gui=bold ctermfg=111 guifg=#87afff
	highlight MarkdownTaskOk cterm=bold gui=bold ctermfg=77 guifg=#5fd75f
	for l:t in ['MarkdownTaskTodo', 'MarkdownTaskOk']
		if empty(prop_type_get(l:t))
			call prop_type_add(l:t, {'highlight': l:t})
		endif
	endfor
endfunction

function! s:DrawBullets() abort
	let l:types = map(range(len(s:bullets)), '"MarkdownBulletSym" . v:val')
		\ + ['MarkdownTaskTodo', 'MarkdownTaskOk']
	call prop_remove({'types': l:types, 'all': 1})
	let l:typing = mode() =~# '^[iR]' ? line('.') : 0
	for l:lnum in range(1, line('$'))
		if l:lnum == l:typing
			continue
		endif
		let l:m = matchlist(getline(l:lnum), '^\( *\)[-*+]\s')
		if empty(l:m) || len(l:m[1]) % 4
			continue
		endif
		let l:col = len(l:m[1]) + 1
		" Only markers the syntax marked, which skips code blocks.
		if synIDattr(synID(l:lnum, l:col, 0), 'name') !=# 'MarkdownBullet'
			continue
		endif
		let l:box = matchstr(getline(l:lnum), '^ *[-*+]\s\[\zs[ xX]\ze\]\s')
		if !empty(l:box)
			let l:done = l:box !=# ' '
			call prop_add(l:lnum, l:col, {
				\ 'type': l:done ? 'MarkdownTaskOk' : 'MarkdownTaskTodo',
				\ 'text': l:done ? '☑' : '☐'})
			continue
		endif
		let l:i = (len(l:m[1]) / 4) % len(s:bullets)
		call prop_add(l:lnum, l:col, {'type': 'MarkdownBulletSym' . l:i,
			\ 'text': s:bullets[l:i][0]})
	endfor
endfunction

call s:BulletColors()
call s:DrawBullets()
augroup MarkdownBulletColors
	autocmd! * <buffer>
	autocmd TextChanged,TextChangedI,BufWinEnter <buffer> call s:DrawBullets()
	autocmd InsertEnter,InsertLeave <buffer> call s:DrawBullets()
	autocmd CursorMovedI <buffer> if line('.') != get(b:, 'bullet_line', 0)
		\ | let b:bullet_line = line('.') | call s:DrawBullets() | endif
augroup END
augroup MarkdownBulletColorScheme
	autocmd!
	autocmd ColorScheme * call s:BulletColors()
augroup END

" Heading lines (style D3): the # marks hidden, the whole line tinted dark in
" its level's color, and its line number in that color on the same tint, so
" the band runs unbroken from the number to the edge (a sign-column bar sat
" apart from the text, past the number column). Syntax
" highlight stops at the text's end, so the full-width tint comes from a sign's
" linehl. Signs go only where the syntax saw a heading, which skips code blocks.
" The # marks are hidden with a window match on those same lines: the syntax
" cannot conceal them, as vim-markdown eats the first # as its region start.
" H1..H6 : [bar gui, bar cterm, line gui, line cterm], bars as s:RainbowHeadings
let s:heading_tints = {
	\ 1: ['#c39bff', 183, '#251a33', 235],
	\ 2: ['#9d8cff', 141, '#1f1c30', 235],
	\ 3: ['#7fb0ff', 111, '#1a2233', 235],
	\ 4: ['#66e066', 77, '#1a2a1a', 235],
	\ 5: ['#ffe14d', 221, '#2a2614', 235],
	\ 6: ['#ffad4d', 215, '#2a1f14', 235],
	\ }

function! s:HeadingSigns() abort
	for [l:level, l:t] in items(s:heading_tints)
		execute 'highlight MarkdownHeadBar' . l:level
			\ . ' cterm=bold gui=bold ctermfg=' . l:t[1] . ' guifg=' . l:t[0]
			\ . ' ctermbg=' . l:t[3] . ' guibg=' . l:t[2]
		execute 'highlight MarkdownHeadLine' . l:level
			\ . ' ctermbg=' . l:t[3] . ' guibg=' . l:t[2]
		" Redefining keeps attributes the new definition leaves out, such as an
		" old text, so the sign is dropped first. Placed signs are put back after.
		silent! call sign_undefine('MarkdownHead' . l:level)
		call sign_define('MarkdownHead' . l:level, {
			\ 'numhl': 'MarkdownHeadBar' . l:level,
			\ 'linehl': 'MarkdownHeadLine' . l:level})
	endfor
endfunction

function! s:DrawHeadings() abort
	call sign_unplace('MarkdownHead', {'buffer': bufnr()})
	if get(w:, 'md_hash_match', 0)
		silent! call matchdelete(w:md_hash_match)
		let w:md_hash_match = 0
	endif
	let l:lines = []
	for l:lnum in range(1, line('$'))
		let l:m = matchstr(getline(l:lnum), '^#\{1,6}\ze\s')
		if empty(l:m)
			continue
		endif
		if synIDattr(synID(l:lnum, 1, 0), 'name') !~# 'H\d\|mkdHeading\|HeadingDelimiter'
			continue
		endif
		call sign_place(0, 'MarkdownHead', 'MarkdownHead' . len(l:m),
			\ bufnr(), {'lnum': l:lnum})
		call add(l:lines, '\%' . l:lnum . 'l')
	endfor
	if !empty(l:lines)
		let w:md_hash_match = matchadd('Conceal',
			\ '^\%(' . join(l:lines, '\|') . '\)#\{1,6} ', 10, -1, {'conceal': ''})
	endif
endfunction

" The heading signs have no text, yet the default signcolumn=auto still opens
" an empty column for them. 'number' draws any sign with text in the number
" column instead, so no column is added.
setlocal signcolumn=number
call s:HeadingSigns()
call s:DrawHeadings()
augroup MarkdownHeadingLines
	autocmd! * <buffer>
	autocmd TextChanged,InsertLeave,BufWinEnter <buffer> call s:DrawHeadings()
augroup END
augroup MarkdownHeadingColorScheme
	autocmd!
	autocmd ColorScheme * call s:HeadingSigns()
augroup END

" Inline code (style B): a grey chip with soft orange text, backticks hidden.
" vim-markdown puts inline code and fenced blocks in one group (mkdCode), so
" inline code gets its own: a match for the opening backtick, defined later so
" it wins where both start, then a span up to the closing one. Fences are
" left alone: their first ` is followed by another `. Each backtick is hidden with no placeholder: a placeholder cell takes the
" default background, a dark box on a tinted line.
syntax match MarkdownInlineTick /\%(^\s*|.*\)\@<!\\\@<!`\ze[^`]\+`/ conceal
	\ nextgroup=MarkdownInlineCode
	\ containedin=mkdNonListItemBlock,mkdListItemLine,mkdListItem,mkdBlockquote,htmlH1,htmlH2,htmlH3,htmlH4,htmlH5,htmlH6
syntax region MarkdownInlineCode start=/[^`]/ matchgroup=MarkdownInlineTick end=/`/
	\ contained oneline concealends
" In a table row the backticks stay, dimmed: hidden ones would shorten a cell
" and break the | columns, which are padded for the full text.
syntax match MarkdownTableTick /\%(^\s*|.*\)\@<=\\\@<!`\ze[^`]\+`/
	\ nextgroup=MarkdownTableCode
	\ containedin=mkdNonListItemBlock,mkdListItemLine,mkdListItem,mkdBlockquote
syntax region MarkdownTableCode start=/[^`]/ matchgroup=MarkdownTableTick end=/`/
	\ contained oneline

function! s:InlineCodeColors() abort
	highlight MarkdownInlineCode ctermfg=216 ctermbg=236 guifg=#ffaf87 guibg=#303030
	highlight link MarkdownTableCode MarkdownInlineCode
	highlight MarkdownTableTick ctermfg=240 guifg=#585858
endfunction
call s:InlineCodeColors()
augroup MarkdownInlineCodeColors
	autocmd!
	autocmd ColorScheme * call s:InlineCodeColors()
augroup END

" Fenced code blocks (style C): every line of the block, fences included, on a
" full-width tint (a sign's linehl, as for headings), the fence lines dimmed.
" The code inside is coloured by its language (g:vim_markdown_fenced_languages
" in vimrc). Nothing is hidden, so editing a fence shows exactly what is there.
" A fence counts only where the syntax marks it, so a ``` inside an indented
" block is left alone.
function! s:CodeColors() abort
	highlight MarkdownCodeLine ctermbg=236 guibg=#1f2430
	for l:g in ['mkdCodeDelimiter', 'mkdCodeStart', 'mkdCodeEnd']
		execute 'highlight ' . l:g . ' ctermfg=240 guifg=#585858'
	endfor
	silent! call sign_undefine('MarkdownCode')
	call sign_define('MarkdownCode', {'linehl': 'MarkdownCodeLine'})
endfunction

function! s:DrawCode() abort
	call sign_unplace('MarkdownCode', {'buffer': bufnr()})
	let l:open = ''
	for l:lnum in range(1, line('$'))
		let l:text = getline(l:lnum)
		let l:m = matchlist(l:text, '^\s*\(```\+\|\~\~\~\+\)')
		let l:is_fence = !empty(l:m) && (empty(l:open) ? 1 : l:m[1] =~# '^' . l:open[0])
			\ && synIDattr(synID(l:lnum, stridx(l:text, l:m[1][0]) + 1, 0), 'name') =~# 'Delimiter\|mkdCodeStart\|mkdCodeEnd'
		if empty(l:open) && !l:is_fence
			continue
		endif
		call sign_place(0, 'MarkdownCode', 'MarkdownCode', bufnr(), {'lnum': l:lnum})
		if l:is_fence
			let l:open = empty(l:open) ? l:m[1] : ''
		endif
	endfor
endfunction

call s:CodeColors()
call s:DrawCode()
augroup MarkdownCodeBlocks
	autocmd! * <buffer>
	autocmd TextChanged,InsertLeave,BufWinEnter <buffer> call s:DrawCode()
augroup END
augroup MarkdownCodeColorScheme
	autocmd!
	autocmd ColorScheme * call s:CodeColors()
augroup END

" Blockquotes (style F): every quote line on a soft full-width tint (a sign's
" linehl), the text in italics, the > marks dimmed. A GitHub alert quote,
" one whose first line is > [!NOTE], [!TIP], [!IMPORTANT], [!WARNING] or
" [!CAUTION], is tinted in its alert's colour, with its line numbers and its
" tag in that colour, bold. Nothing is hidden. The > belongs to the quote's
" own start pattern, where no syntax item can match, so it and the tag are
" coloured by window matches. A line counts only where the syntax saw a
" quote, which skips code blocks.
" alert : [gui, cterm, line gui, line cterm]
let s:alerts = {
	\ 'NOTE':      ['#5f87ff', 69,  '#1c2233', 235],
	\ 'TIP':       ['#5fd75f', 77,  '#1c2a1e', 235],
	\ 'IMPORTANT': ['#af87ff', 141, '#251c33', 235],
	\ 'WARNING':   ['#d7af5f', 179, '#2b2620', 235],
	\ 'CAUTION':   ['#ff5f5f', 203, '#331c1c', 235],
	\ }

function! s:QuoteColors() abort
	highlight MarkdownQuoteLine ctermbg=235 guibg=#262626
	highlight mkdBlockquote cterm=italic gui=italic ctermfg=248 guifg=#a8a8a8
	highlight MarkdownQuoteMark ctermfg=240 guifg=#585858
	silent! call sign_undefine('MarkdownQuote')
	call sign_define('MarkdownQuote', {'linehl': 'MarkdownQuoteLine'})
	for [l:name, l:c] in items(s:alerts)
		execute 'highlight MarkdownAlert' . l:name . ' cterm=bold gui=bold'
			\ . ' ctermfg=' . l:c[1] . ' guifg=' . l:c[0]
		execute 'highlight MarkdownAlertLine' . l:name
			\ . ' ctermbg=' . l:c[3] . ' guibg=' . l:c[2]
		execute 'highlight MarkdownAlertNum' . l:name . ' cterm=bold gui=bold'
			\ . ' ctermfg=' . l:c[1] . ' guifg=' . l:c[0]
			\ . ' ctermbg=' . l:c[3] . ' guibg=' . l:c[2]
		silent! call sign_undefine('MarkdownAlert' . l:name)
		call sign_define('MarkdownAlert' . l:name, {
			\ 'linehl': 'MarkdownAlertLine' . l:name,
			\ 'numhl': 'MarkdownAlertNum' . l:name})
	endfor
endfunction

function! s:DrawQuotes() abort
	call sign_unplace('MarkdownQuote', {'buffer': bufnr()})
	for l:id in get(w:, 'md_quote_matches', [])
		silent! call matchdelete(l:id)
	endfor
	let w:md_quote_matches = []
	let l:lines = []
	let l:tags = {}
	let l:alert = ''
	let l:prev = 0
	for l:lnum in range(1, line('$'))
		let l:text = getline(l:lnum)
		let l:col = match(l:text, '^\s*\zs>')
		if l:col < 0 || synIDattr(synID(l:lnum, l:col + 1, 0), 'name') !=# 'mkdBlockquote'
			continue
		endif
		" A quote's first line decides whether it is an alert.
		if l:prev != l:lnum - 1
			let l:alert = toupper(matchstr(l:text, '^\s*>\s*\[!\zs\a\+\ze\]'))
			let l:alert = has_key(s:alerts, l:alert) ? l:alert : ''
			if !empty(l:alert)
				let l:tags[l:alert] = add(get(l:tags, l:alert, []), '\%' . l:lnum . 'l')
			endif
		endif
		let l:prev = l:lnum
		call sign_place(0, 'MarkdownQuote',
			\ empty(l:alert) ? 'MarkdownQuote' : 'MarkdownAlert' . l:alert,
			\ bufnr(), {'lnum': l:lnum})
		call add(l:lines, '\%' . l:lnum . 'l')
	endfor
	if !empty(l:lines)
		call add(w:md_quote_matches, matchadd('MarkdownQuoteMark',
			\ '^\%(' . join(l:lines, '\|') . '\)\s*\zs>\%(\s*>\)*', 20))
	endif
	for [l:name, l:at] in items(l:tags)
		call add(w:md_quote_matches, matchadd('MarkdownAlert' . l:name,
			\ '\c^\%(' . join(l:at, '\|') . '\)\s*>\s*\zs\[!\a\+\]', 20))
	endfor
endfunction

call s:QuoteColors()
call s:DrawQuotes()
augroup MarkdownQuotes
	autocmd! * <buffer>
	autocmd TextChanged,InsertLeave,BufWinEnter <buffer> call s:DrawQuotes()
augroup END
augroup MarkdownQuoteColorScheme
	autocmd!
	autocmd ColorScheme * call s:QuoteColors()
augroup END

" Links (style B): link text and bare or <angle> URLs blue and underlined;
" the [ ]( ) marks and a link's URL dimmed. Nothing is hidden: vimrc keeps
" g:vim_markdown_conceal off so URLs stay visible.
function! s:LinkColors() abort
	highlight mkdLink cterm=underline gui=underline ctermfg=111 guifg=#87afff
	highlight mkdInlineURL cterm=underline gui=underline ctermfg=111 guifg=#87afff
	highlight mkdDelimiter ctermfg=240 guifg=#585858
	highlight mkdURL ctermfg=240 guifg=#585858
endfunction
call s:LinkColors()
augroup MarkdownLinkColors
	autocmd!
	autocmd ColorScheme * call s:LinkColors()
augroup END
