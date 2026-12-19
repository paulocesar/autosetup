# shellcheck shell=bash
# Sourced by the integration scripts (needs check, $U and $home from the caller).
# shellcheck disable=SC2154  # home and U are set by the caller
#
# check_languages MODE: open a sample file per supported language as $U and check
# that the filetype is detected and highlighting is on: Vim/Neovim syntax, or
# treesitter in experimental mode.

langdir=/tmp/langs

write_lang_samples() {
  mkdir -p "$langdir"
  printf 'const a = 1;\n' >"$langdir/a.js"
  printf 'let a: number = 1;\n' >"$langdir/a.ts"
  printf 'package main\n\nfunc main() {}\n' >"$langdir/a.go"
  printf 'local a = 1\n' >"$langdir/a.lua"
  printf '<!DOCTYPE html>\n<p>hi</p>\n' >"$langdir/a.html"
  printf 'p { color: red; }\n' >"$langdir/a.css"
  printf '{"a": 1}\n' >"$langdir/a.json"
  printf '<?xml version="1.0"?>\n<a/>\n' >"$langdir/a.xml"
  printf 'const a = <p>hi</p>;\n' >"$langdir/a.jsx"
  chmod -R a+rX "$langdir"
}

# lang_status MODE EXT: prints "<filetype> <highlighting: 1 or 0>" for $langdir/a.EXT
lang_status() {
  local f="$langdir/a.$2" out=/tmp/lang.out
  rm -f "$out"
  case $1 in
    legacy)
      (cd "$home" && runuser -u "$U" -- vim -E -s -i NONE -u "$home/.vimrc" \
        +"redir! > $out" +'silent echo &filetype (exists("b:current_syntax") ? 1 : 0)' +'redir END' +qa "$f") ;;
    modern)
      (cd "$home" && runuser -u "$U" -- nvim --headless \
        +"lua io.stdout:write(vim.bo.filetype .. ' ' .. ((vim.b.current_syntax or vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()]) and 1 or 0) .. '\n')" \
        +qa "$f") >"$out" 2>&1 ;; # Neovim highlights Lua with its bundled treesitter parser
    experimental)
      (cd "$home" && runuser -u "$U" -- /usr/local/bin/nvim --headless \
        +"lua io.stdout:write(vim.bo.filetype .. ' ' .. (vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()] and 1 or 0) .. '\n')" \
        +qa "$f") >"$out" 2>&1 ;;
  esac
  tr -s '\n' ' ' <"$out" | sed 's/^ *//; s/ *$//'
}

check_languages() {
  write_lang_samples
  local spec ext ft status
  # vim-jsx (legacy, modern) treats every .js file as possible JSX: javascript.jsx
  for spec in "js javascript(\.jsx)?" "ts typescript" "go go" "lua lua" "html html" "css css" \
    "json json" "xml xml" "jsx (javascriptreact|javascript\.jsx)"; do
    read -r ext ft <<<"$spec"
    status="$(lang_status "$1" "$ext")"
    check "$1 $ext: filetype $ft, highlighted ($status)" bash -c "grep -Eqx '$ft 1' <<<'$status'"
  done
}
