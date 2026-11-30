" Rainbow-colored Markdown headings (H1..H6).
"
" Covers both the built-in markdown syntax (markdownH1..H6) and the
" preservim/vim-markdown plugin (which highlights headings via htmlH1..H6).
" This file lives under ~/dot/config/vim/after, so it runs after the main
" syntax has defined those groups.

function! s:RainbowHeadings() abort
	" VIBGYOR order, H1..H6 : [gui hex, cterm 256]
	let l:colors = {
		\ 1: ['#a05cff', 135],
		\ 2: ['#6a5acd', 62],
		\ 3: ['#4d88ff', 69],
		\ 4: ['#33cc33', 70],
		\ 5: ['#ffd700', 220],
		\ 6: ['#ff8c00', 208],
		\ }
	for [l:level, l:pair] in items(l:colors)
		let [l:gui, l:cterm] = l:pair
		for l:group in ['markdownH' . l:level, 'htmlH' . l:level]
			execute 'highlight ' . l:group
				\ . ' cterm=bold gui=bold'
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
" The marker stays hidden on the cursor line in Normal and Visual mode, or it
" would show beside its symbol. In Insert mode the cursor line shows the raw
" `- ` and gets no symbol: with both, the cursor lands one cell short.
setlocal concealcursor=nvc

function! s:BulletColors() abort
	for l:i in range(len(s:bullets))
		execute 'highlight MarkdownBulletSym' . l:i
			\ . ' cterm=bold ctermfg=' . s:bullets[l:i][1] . ' gui=bold'
		if empty(prop_type_get('MarkdownBulletSym' . l:i))
			call prop_type_add('MarkdownBulletSym' . l:i,
				\ {'highlight': 'MarkdownBulletSym' . l:i})
		endif
	endfor
endfunction

function! s:DrawBullets() abort
	let l:types = map(range(len(s:bullets)), '"MarkdownBulletSym" . v:val')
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
