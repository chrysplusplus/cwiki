---
title: Example Wiki Index Page #autogen
author: chrysplusplus #autogen
date: 2026-11-09 #autogen
features: [autotitle, autoauthor, autodate]
...

Example Wiki Index Page
===

This is an example wiki with a brief description, used to aid the development of
cwiki.

This is the beginning of the example wiki.

[example link](Example Wiki:subdir/subdir_page) inner inner [another link](file://.cwiki)
with a [bad link](nonsense://nothing_much)

[goto](Example Wiki 2:page)

## TODO LIST

- [x] change buffer storage to plugin buffer table storage
- [x] initial position of cursor on title
- [ ] text objects (sections and links, maybe?)
- [x] refactor registered wikis into map
- [x] insert enter:
- [x] ext marks
- [ ] traversal:
  - [ ] recursive ???
  - [ ] get "skipped region" between end of first mark and start of second mark
  - [ ] check "skipped region" for any missed marks (use get_text instead of
    get_lines for this)
  - [ ] if "skipped region" contains misses, traverse to those instead of the
    discovered mark (be careful not to recursive check for skipped regions)
- [x] link navigation:
  - [x] link next
  - [x] link prev
  - [x] header next
  - [x] header prev
- [ ] open link:
  - [x] cwiki links
  - [ ] handle empty link_text case
  - [ ] handle link anchors
- [ ] writing links:
  - [ ] ctags storage
  - [ ] omni-function completion for link pages and anchors
- [ ] features:
  - [ ] autotitle
  - [ ] autoauthor
  - [ ] autodate
  - [ ] spell
- [ ] telescope integration
- [ ] export to html, etc.
- [ ] format-expr

## Tags Section

[tags](tags)

