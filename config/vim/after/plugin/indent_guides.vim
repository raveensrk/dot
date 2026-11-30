let g:indent_guides_indent_levels = 30
let g:indent_guides_color_change_percent = 10
let g:indent_guides_auto_colors = 1
let g:indent_guides_guide_size = 1
" Off at startup; <Leader>ig toggles them.
let g:indent_guides_enable_on_vim_startup = 0
nmap <silent> <Leader>ig <Plug>IndentGuidesToggle
