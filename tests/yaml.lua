-- Unit testing for lua/cwiki/yaml.lua

local common = require("tests.common")
local report_pass = common.report_pass
local report_fail = common.report_fail

local yaml = require("cwiki.yaml")
local TokenType = yaml.TokenType

local util = require("cwiki.util")

local DATA_FILES_DIR = "tests/datafiles/"

local M = {}

-- Check structed of received tokens matches expected; return "pass" or "fail"
-- and a message
local function check_tokens(expected, received)
  local nreceived = #received
  local nexpected = #expected
  if nreceived < nexpected then
    return "fail", string.format("Too few tokens: expected %d, got %d", nexpected, nreceived)
  elseif nreceived > nexpected then
    return "fail", string.format("Too many tokens: expected %d, got %d", nexpected, nreceived)
  end

  for i = 1, nreceived do
    local token = received[i]
    for k, v in pairs(expected[i]) do
      if token[k] ~= v then
        return "fail", string.format("Token %d has the wrong %s: expected %s, got %s", i, k, v, token[k])
      end
    end
  end

  return "pass", ""
end

-- Return test status and message as test result/report
local function test_result(testrun, status, msg)
  if status == "pass" then
    return report_pass(testrun)
  elseif status == "fail" then
    return report_fail(testrun, msg)
  else
    error(string.format("Unknown test status: %s", status))
  end
end

-- Return list of tokens yielded by tokenising the received source in block
-- context, iterating up to a received limit
local function generate_block_tokens(source, limit)
  local tokens = {}
  local tokeniser = yaml.Tokeniser:new(source)
  for _ = 1, limit do
    table.insert(tokens, tokeniser:next())
  end
  return tokens
end

-- Return list of tokens yielded by tokenising the received source in flow
-- context, iterating up to a received limit
local function generate_flow_tokens(source, limit)
  local tokens = {}
  local tokeniser = yaml.Tokeniser:new(source)
  tokeniser:use_flow_context()
  for _ = 1, limit do
    table.insert(tokens, tokeniser:next())
  end
  return tokens
end

-- Return list of tokens yielded by tokenising the received source in folded
-- context, iterating up to a received limit
local function generate_folded_tokens(source, limit)
  local tokens = {}
  local tokeniser = yaml.Tokeniser:new(source)
  tokeniser:use_folded_context()
  for _ = 1, limit do
    table.insert(tokens, tokeniser:next())
  end
  return tokens
end

-- Return the document tree at the end of parsing the received source
local function generate_document(source)
  local parser = yaml.Parser:new(source)
  for t in parser.token_stream:iter() do
    parser:parse_token(t)
  end
  return parser.document_tree
end

-- Return the document parsed by yaml.parse_document on a token stream
-- constructed from the received source
local function generate_document_2(source)
  local token_stream = yaml.tokeniser_stream_adaptor(yaml.Tokeniser:new(source))
  return yaml.parse_document(token_stream)
end

-- Check the structure of the received table matches that of the expected
-- table; return "pass" or "fail" and a message
local function check_table(root_label, expected, received)
  local nodes_to_check = { { root_label, expected, received } }
  while #nodes_to_check > 0 do
    local _next = table.remove(nodes_to_check, 1)
    local loc, expect_node, rec_node = _next[1], _next[2], _next[3]
    if rec_node == nil then
      return "fail", string.format("Node at %s is nil", loc)
    end

    for k, v in pairs(expect_node) do
      local node_loc = loc .. "." .. k
      local rec_v = rec_node[k]
      if type(v) == "table" then
        table.insert(nodes_to_check, { node_loc, v, rec_v })
      elseif rec_v ~= v then
        return "fail", string.format("Wrong value at %s: expected %s, got %s", node_loc, tostring(v), tostring(rec_v))
      end
    end
  end

  return "pass", ""
end

-- Check the structure of the received document matches that of the expected
-- table; return "pass" or "fail" and a message
local function check_document(expected, received)
  return check_table("root", expected, received)
end

-- Check that the received data table matches the expected data table
local function check_data_table(expected, received)
  return check_table("data_table", expected, received)
end

function M.test_empty_source_tokens(testrun)
  local source = ""
  local expected = {
    { type = TokenType.DocumentEnd, }
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_comment_tokens(testrun)
  local source = [[
one # comment
two]]
  local expected = {
    { text = "one", type = TokenType.PlainScalar, line = 1, col = 1, indent = 0, },
    { text = "two", type = TokenType.PlainScalar, line = 2, col = 1, indent = 0, },
    { type = TokenType.DocumentEnd }
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_plain_scalar(testrun)
  local source = "test"
  local expected = {
    { type = TokenType.PlainScalar, text = "test", indent = 0, line = 1, col = 1},
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_seq_single_entry_tokens(testrun)
  local source = "- entry"
  local expected = {
    { type = TokenType.Seq, indent = 0, line = 1, col = 1 },
    { type = TokenType.PlainScalar, text = "entry", indent = 0, line = 1, col = 3 },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_seq_multi_entry_tokens(testrun)
  local source = [[
- one
- two]]
  local expected = {
    { type = TokenType.Seq, indent = 0, line = 1, col = 1 },
    { type = TokenType.PlainScalar, text = "one", indent = 0, line = 1, col = 3 },
    { type = TokenType.Seq, indent = 0, line = 2, col = 1 },
    { type = TokenType.PlainScalar, text = "two", indent = 0, line = 2, col = 3 },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_unescaped_scalar_tokens(testrun)
  local source = "'apple'"
  local expected = {
    { type = TokenType.SingleQuote, indent = 0, line = 1, col = 1},
    { type = TokenType.UnescapedScalar, text = "apple", indent = 0, line = 1, col = 2 },
    { type = TokenType.SingleQuote, indent = 0, line = 1, col = 7 },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_empty_unescaped_scalar_tokens(testrun)
  local source = "''"
  local expected = {
    { type = TokenType.SingleQuote, indent = 0, line = 1, col = 1 },
    { type = TokenType.UnescapedScalar, text = "", indent = 0, line = 1, col = 2 },
    { type = TokenType.SingleQuote, indent = 0, line = 1, col = 2 },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_unescaped_scalar_with_quote_tokens(testrun)
  local source = "'tom''s ball'"
  local expected = {
    { type = TokenType.SingleQuote, indent = 0, line = 1, col = 1 },
    { type = TokenType.UnescapedScalar, text = "tom's ball", indent = 0, line = 1, col = 2 },
    { type = TokenType.SingleQuote, indent = 0, line = 1, col = 13 },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_unescaped_scalar_with_one_newline_tokens(testrun)
  local source = [[
'one
two']]
  local expected = {
    { type = TokenType.SingleQuote, indent = 0, line = 1, col = 1 },
    { type = TokenType.UnescapedScalar, text = "one two", indent = 0, line = 1, col = 2, },
    { type = TokenType.SingleQuote, indent = 0, line = 2, col = 4 },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_unescaped_scalar_with_multi_newline_tokens(testrun)
  local source = [[
'one

two']]
  local expected = {
    { type = TokenType.SingleQuote, indent = 0, line = 1, col = 1 },
    { type = TokenType.UnescapedScalar, text = "one\ntwo", indent = 0, line = 1, col = 2 },
    { type = TokenType.SingleQuote, indent = 0, line = 3, col = 4 },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_escaped_scalar_tokens(testrun)
  local source = '"apple"'
  local expected = {
    { type = TokenType.DoubleQuote, indent = 0, line = 1, col = 1 },
    { type = TokenType.EscapedScalar, text = "apple", indent = 0, line = 1, col = 2 },
    { type = TokenType.DoubleQuote, indent = 0, line = 1, col = 7 },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_escaped_scalar_with_multi_newline_tokens(testrun)
  local source = [[
"one

two"]]
  local expected = {
    { type = TokenType.DoubleQuote, indent = 0, line = 1, col = 1, },
    { type = TokenType.EscapedScalar, text = "one\ntwo", indent = 0, line = 1, col = 2, },
    { type = TokenType.DoubleQuote, indent = 0, line = 3, col = 4, },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_escaped_scalar_with_one_newline_tokens(testrun)
  local source = [[
"one
two"]]
  local expected = {
    { type = TokenType.DoubleQuote, indent = 0, line = 1, col = 1, },
    { type = TokenType.EscapedScalar, text = "one two", indent = 0, line = 1, col = 2, },
    { type = TokenType.DoubleQuote, indent = 0, line = 2, col = 4, },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_empty_escaped_scalar_tokens(testrun)
  local source = '""'
  local expected = {
    { type = TokenType.DoubleQuote, indent = 0, line = 1, col = 1, },
    { type = TokenType.EscapedScalar, text = "", indent = 0, line = 1 , col = 2, },
    { type = TokenType.DoubleQuote, indent = 0, line = 1, col = 2, },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_escaped_scalar_with_escaped_newline_tokens(testrun)
  local source = '"one\\ntwo"'
  local expected = {
    { type = TokenType.DoubleQuote, indent = 0, line = 1, col = 1 },
    { type = TokenType.EscapedScalar, text = "one\ntwo", indent = 0, line = 1, col = 2, },
    { type = TokenType.DoubleQuote, indent = 0, line = 1, col = 10, },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_escaped_scalar_with_bad_escaped_character(testrun)
  local status, err = pcall(function ()
    local tokeniser = yaml.Tokeniser:new '"ba\\d"'
    for _ = 1, 3 do
      tokeniser:next()
    end
  end)
  if not status and err:find("Unrecognised escape character \\d: line 1, col 4") then
    return report_pass(testrun)
  elseif not status then
    return report_fail(testrun, "Error message has been changed")
  else
    return report_fail(testrun, "Tokeniser did not yield an error")
  end
end

function M.test_escaped_scalar_with_last_character_escaped(testrun)
  local status, err = pcall(function ()
    local tokeniser = yaml.Tokeniser:new '"\\'
    for _ = 1, 3 do
      tokeniser:next()
    end
  end)
  if not status and err:find("Lone escape character at end%-of%-file: line 1, col 2") then
    return report_pass(testrun)
  elseif not status then
    return report_fail(testrun, "Error message has been changed")
  else
    return report_fail(testrun, "Tokeniser did not yield an error")
  end
end

function M.test_anchor_name_tokens(testrun)
  local source = "&anchor_name_1"
  local expected = {
    { type = TokenType.Anchor, indent = 0, line = 1, col = 1, },
    { type = TokenType.AnchorName, text = "anchor_name_1", indent = 0, line = 1, col = 2, },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_alias_tokens(testrun)
  local source = "*anchor_name_1"
  local expected = {
    { type = TokenType.Alias, indent = 0, line = 1, col = 1, },
    { type = TokenType.AnchorName, text = "anchor_name_1", indent = 0, line = 1, col = 2, },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_bad_anchor_name_tokens(testrun)
  local source = "&6anchor"
  local expected = {
    { type = TokenType.Anchor, indent = 0, line = 1, col = 1, },
    { type = TokenType.PlainScalar, text = "6anchor", indent = 0, line = 1, col = 2, },
    { type = TokenType.DocumentEnd },
  }
  local tokens = generate_block_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_debug_tokeniser_state_coverage(testrun)
  if not DEBUG then return end
  for state = 1, util.enum_max(yaml.TokeniserState) do
    local tokeniser = yaml.Tokeniser:new ""
    tokeniser.state = state
    local status, err = pcall(tokeniser.next, tokeniser)
    if not status and err:find("Unreachable") then
      return report_fail(testrun, string.format("Missing coverage for %s", util.enum_to_string(yaml.TokeniserState, state)))
    elseif not status then
      return report_fail(testrun, string.format("Error for %s: %s", util.enum_to_string(yaml.TokeniserState, state), err))
    end
  end
  return report_pass(testrun)
end

function M.test_flow_empty_tokens(testrun)
  local source = ""
  local expected = {
    { type = DocumentEnd }
  }
  local tokens = generate_flow_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_flow_whitespace_tokens(testrun)
  local source = "one\n\t\ntwo\nthree"
  local expected = {
    { type = TokenType.PlainScalar, text = "one", line = 1, col = 1 },
    { type = TokenType.PlainScalar, text = "two", line = 3, col = 1 },
    { type = TokenType.PlainScalar, text = "three", line = 4, col = 1 },
    { type = TokenType.DocumentEnd, text = "" },
  }
  local tokens = generate_flow_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_flow_comment_tokens(testrun)
  local source = "one # comment\ntwo"
  local expected = {
    { type = TokenType.PlainScalar, text = "one", line = 1, col = 1 },
    { type = TokenType.PlainScalar, text = "two", line = 2, col = 1 },
    { type = TokenType.DocumentEnd, text = "" },
  }
  local tokens = generate_flow_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_flow_special_characters_tokens(testrun)
  local source = ">-:[]{}, scalar, scalar"
  local expected = {
    { type = TokenType.Folded, text = ">", line = 1, col = 1 },
    { type = TokenType.Seq, text = "-", line = 1, col = 2 },
    { type = TokenType.MapValue, text = ":", line = 1, col = 3 },
    { type = TokenType.SeqBegin, text = "[", line = 1, col = 4 },
    { type = TokenType.SeqEnd, text = "]", line = 1, col = 5 },
    { type = TokenType.MapBegin, text = "{", line = 1, col = 6 },
    { type = TokenType.MapEnd, text = "}", line = 1, col = 7 },
    { type = TokenType.Collect, text = ",", line = 1, col = 8 },
    { type = TokenType.PlainScalar, text = "scalar", line = 1, col = 10 },
    { type = TokenType.Collect, text = ",", line = 1, col = 16 },
    { type = TokenType.PlainScalar, text = "scalar", line = 1, col = 18 },
    { type = TokenType.DocumentEnd, text = "" },
  }
  local tokens = generate_flow_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_flow_plain_scalar_tokens(testrun)
  local source = [[
one* two& three, four} five{ six] seven[ eight: nine"" ten# comment
eleven
twelve'
thirteen]]
  local expected = {
    { type = TokenType.PlainScalar, text = "one", line = 1, col = 1 },
    { type = TokenType.Alias, text = "*", line = 1, col = 4 },
    { type = TokenType.PlainScalar, text = "two", line = 1, col = 6 },
    { type = TokenType.Anchor, text = "&", line = 1, col = 9 },
    { type = TokenType.PlainScalar, text = "three", line = 1, col = 11 },
    { type = TokenType.Collect, text = ",", line = 1, col = 16 },
    { type = TokenType.PlainScalar, text = "four", line = 1, col = 18 },
    { type = TokenType.MapEnd, text = "}", line = 1, col = 22 },
    { type = TokenType.PlainScalar, text = "five", line = 1, col = 24 },
    { type = TokenType.MapBegin, text = "{", line = 1, col = 28 },
    { type = TokenType.PlainScalar, text = "six", line = 1, col = 30 },
    { type = TokenType.SeqEnd, text = "]", line = 1, col = 33 },
    { type = TokenType.PlainScalar, text = "seven", line = 1, col = 35 },
    { type = TokenType.SeqBegin, text = "[", line = 1, col = 40 },
    { type = TokenType.PlainScalar, text = "eight", line = 1, col = 42 },
    { type = TokenType.MapValue, text = ":", line = 1, col = 47 },
    { type = TokenType.PlainScalar, text = "nine", line = 1, col = 49 },
    { type = TokenType.DoubleQuote, text = "\"", line = 1, col = 53 },
    { type = TokenType.EscapedScalar, text = "", line = 1, col = 54 },
    { type = TokenType.DoubleQuote, text = "\"", line = 1, col = 54 },
    { type = TokenType.PlainScalar, text = "ten", line = 1, col = 56 },
    { type = TokenType.PlainScalar, text = "eleven", line = 2, col = 1 },
    { type = TokenType.PlainScalar, text = "twelve'", line = 3, col = 1 },
    { type = TokenType.PlainScalar, text = "thirteen", line = 4, col = 1 },
    { type = TokenType.DocumentEnd, text = "" },
  }
  local tokens = generate_flow_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_flow_unescaped_scalar_tokens(testrun)
  local source = "'one' 'two''' 'three\nnext word' 'four\n\nnext line' 'five"
  local expected = {
    { type = TokenType.SingleQuote, text = "'", line = 1, col = 1 },
    { type = TokenType.UnescapedScalar, text = "one", line = 1, col = 2 },
    { type = TokenType.SingleQuote, text = "'", line = 1, col = 5 },
    { type = TokenType.SingleQuote, text = "'", line = 1, col = 7 },
    { type = TokenType.UnescapedScalar, text = "two'", line = 1, col = 8 },
    { type = TokenType.SingleQuote, text = "'", line = 1, col = 13 },
    { type = TokenType.SingleQuote, text = "'", line = 1, col = 15 },
    { type = TokenType.UnescapedScalar, text = "three next word", line = 1, col = 16 },
    { type = TokenType.SingleQuote, text = "'", line = 2, col = 10 },
    { type = TokenType.SingleQuote, text = "'", line = 2, col = 12 },
    { type = TokenType.UnescapedScalar, text = "four\nnext line", line = 2, col = 13 },
    { type = TokenType.SingleQuote, text = "'", line = 4, col = 10 },
    { type = TokenType.SingleQuote, text = "'", line = 4, col = 12 },
    { type = TokenType.UnescapedScalar, text = "five", line = 4, col = 13 },
    { type = TokenType.DocumentEnd, text = "" },
  }
  local tokens = generate_flow_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_tokeniser_state_find_flow_escaped_scalar_end(testrun)
  local source = '"one" "two\nnext word" "three\n\nnext line" "four'
  local expected = {
    { type = TokenType.DoubleQuote, text = "\"", line = 1, col = 1 },
    { type = TokenType.EscapedScalar, text = "one", line = 1, col = 2 },
    { type = TokenType.DoubleQuote, text = "\"", line = 1, col = 5 },
    { type = TokenType.DoubleQuote, text = "\"", line = 1, col = 7 },
    { type = TokenType.EscapedScalar, text = "two next word", line = 1, col = 8 },
    { type = TokenType.DoubleQuote, text = "\"", line = 2, col = 10 },
    { type = TokenType.DoubleQuote, text = "\"", line = 2, col = 12 },
    { type = TokenType.EscapedScalar, text = "three\nnext line", line = 2, col = 13 },
    { type = TokenType.DoubleQuote, text = "\"", line = 4, col = 10 },
    { type = TokenType.DoubleQuote, text = "\"", line = 4, col = 12 },
    { type = TokenType.EscapedScalar, text = "four", line = 4, col = 13 },
    { type = TokenType.DocumentEnd, text = "" },
  }
  local tokens = generate_flow_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_flow_anchor_name_tokens(testrun)
  local source = "&anchor *anchor two"
  local expected = {
    { type = TokenType.Anchor, text = "&", line = 1, col = 1 },
    { type = TokenType.AnchorName, text = "anchor", line = 1, col = 2 },
    { type = TokenType.Alias, text = "*", line = 1, col = 9 },
    { type = TokenType.AnchorName, text = "anchor", line = 1, col = 10 },
    { type = TokenType.PlainScalar, text = "two", line = 1, col = 17 },
    { type = TokenType.DocumentEnd, text = "" },
  }
  local tokens = generate_flow_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_folded_scalar_tokens(testrun)
  local source = [[
  line one.
  still line one.

  line two.
    still line two, despite indent

    line three, indented
    line four, indented

next scalar]]
  local expected = {
    { type = TokenType.FoldIndent,  indent = 0,                              line = 1 },
    { type = TokenType.FoldLine,    text = "line one.",                      line = 1,  col = 3 },
    { type = TokenType.FoldIndent,  indent = 0,                              line = 2 },
    { type = TokenType.FoldLine,    text = "still line one.",                line = 2,  col = 3 },
    { type = TokenType.FoldNewline },
    { type = TokenType.FoldIndent,  indent = 0,                              line = 4 },
    { type = TokenType.FoldLine,    text = "line two.",                      line = 4,  col = 3 },
    { type = TokenType.FoldIndent,  indent = 2,                              line = 5 },
    { type = TokenType.FoldLine,    text = "still line two, despite indent", line = 5,  col = 5 },
    { type = TokenType.FoldNewline },
    { type = TokenType.FoldIndent,  indent = 2,                              line = 7 },
    { type = TokenType.FoldLine,    text = "line three, indented",           line = 7,  col = 5 },
    { type = TokenType.FoldIndent,  indent = 2,                              line = 8 },
    { type = TokenType.FoldLine,    text = "line four, indented",            line = 8,  col = 5 },
    { type = TokenType.FoldNewline },
    { type = TokenType.FoldEnd },
  }
  local tokens = generate_folded_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_folded_scalar_empty_newline_ending_tokens(testrun)
  local source = [[
  line one
]]
  local expected = {
    { type = TokenType.FoldIndent,  indent = 0,        line = 1 },
    { type = TokenType.FoldLine,    text = "line one", line = 1, col = 3 },
    { type = TokenType.FoldNewline },
  }
  local tokens = generate_folded_tokens(source, #expected)
  local status, msg = check_tokens(expected, tokens)
  return test_result(testrun, status, msg)
end

function M.test_single_plain_scalar_document(testrun)
  local source = "yaml"
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Scalar,
      content = "yaml",
      indent = 0,
    },
  }

  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_empty_document(testrun)
  local source = ""
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {},
  }

  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_simple_sequence_document(testrun)
  local source = [[
- item 1
- item 2
- item 3
- item 4
- item 5]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Sequence,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.Scalar,
          content = "item 1",
          indent = 2,
        },
        {
          type = yaml.DocumentNode.Scalar,
          content = "item 2",
          indent = 2,
        },
        {
          type = yaml.DocumentNode.Scalar,
          content = "item 3",
          indent = 2,
        },
        {
          type = yaml.DocumentNode.Scalar,
          content = "item 4",
          indent = 2,
        },
        {
          type = yaml.DocumentNode.Scalar,
          content = "item 5",
          indent = 2,
        },
      },
    },
  }

  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_simple_mapping_document(testrun)
  local source = [[
key 1: value 1
key 2: value 2]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Mapping,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            content = "key 1",
            indent = 0,
          },
          value = {
            type = yaml.DocumentNode.Scalar,
            content = "value 1",
            indent = 0,
          },
        },
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            content = "key 2",
            indent = 0,
          },
          value = {
            type = yaml.DocumentNode.Scalar,
            content = "value 2",
            indent = 0,
          },
        },
      },
    },
  }

  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M._unused_test_debug_parser_context_coverage(testrun)
  if not DEBUG then return end
  for context = 1, util.enum_max(yaml.ParserContext) do
    local parser = yaml.Parser:new ""
    parser.context = context
    local status, err = pcall(parser.parse_token, parser, { type = TokenType.DocumentEnd })
    if not status and err:find("Unreachable") then
      return report_fail(testrun, string.format("Missing coverage for %s", util.enum_to_string(yaml.ParserContext, context)))
    end
  end
  return report_pass(testrun)
end

function M.test_commented_document(testrun)
  local source = [[
# comment
very important]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Scalar,
      content = "very important",
      indent = 0
    },
  }

  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_sequence_in_mapping_document(testrun)
  local source = [[
list 1:
  - entry 1
  - entry 2
  - entry 3
list 2:
  - entry 1
  - entry 2
not a list: just a value
list 3:
  - entry 1]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Mapping,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "list 1",
          },
          value = {
            type = yaml.DocumentNode.Sequence,
            indent = 2,
            content = {
              {
                type = yaml.DocumentNode.Scalar,
                indent = 4,
                content = "entry 1",
              },
              {
                type = yaml.DocumentNode.Scalar,
                indent = 4,
                content = "entry 2",
              },
              {
                type = yaml.DocumentNode.Scalar,
                indent = 4,
                content = "entry 3",
              },
            },
          },
        },
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "list 2",
          },
          value = {
            type = yaml.DocumentNode.Sequence,
            indent = 2,
            content = {
              {
                type = yaml.DocumentNode.Scalar,
                indent = 4,
                content = "entry 1",
              },
              {
                type = yaml.DocumentNode.Scalar,
                indent = 4,
                content = "entry 2",
              },
            },
          },
        },
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "not a list",
          },
          value = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "just a value",
          },
        },
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "list 3",
          },
          value = {
            type = yaml.DocumentNode.Sequence,
            indent = 2,
            content = {
              {
                type = yaml.DocumentNode.Scalar,
                indent = 4,
                content = "entry 1",
              },
            },
          },
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_folded_scalar_document(testrun)
  local source = [[>
    A simple sentence is a sentence having no coordinate or
    subordinate clauses.]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Scalar,
      indent = 0,
      content = "A simple sentence is a sentence having no coordinate or subordinate clauses.",
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_folded_map_value_document(testrun)
  local source = [[
title: Bad Times
author: A. Bangman
description: >
  Two boys went out to the villa on the mountains and
  they didn't ever come back. Tim E. Wonk goes to
  investigate.

    "A wonderful exploration of madness and civilisation"
    -- Foucault

  Get it!!

  Now!!
length: 154 pages]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Mapping,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "title",
          },
          value = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "Bad Times",
          },
        },
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "author",
          },
          value = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "A. Bangman",
          },
        },
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "description",
          },
          value = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "Two boys went out to the villa on the mountains and they didn't ever come back. Tim E. Wonk goes to investigate.\n\n  \"A wonderful exploration of madness and civilisation\"\n  -- Foucault\n\nGet it!!\n\nNow!!",
          },
        },
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "length",
          },
          value = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "154 pages",
          },
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_mapping_in_mapping_document(testrun)
  local source = [[
president:
  name: Big Wallaman
  age: 12
vice president:
  name: Lesser Wallaman
  age: 14]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Mapping,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "president",
          },
          value = {
            type = yaml.DocumentNode.Mapping,
            indent = 2,
            content = {
              {
                type = yaml.DocumentNode.MappingEntry,
                indent = 2,
                key = {
                  type = yaml.DocumentNode.Scalar,
                  indent = 2,
                  content = "name",
                },
                value = {
                  type = yaml.DocumentNode.Scalar,
                  indent = 2,
                  content = "Big Wallaman",
                },
              },
              {
                type = yaml.DocumentNode.MappingEntry,
                indent = 2,
                key = {
                  type = yaml.DocumentNode.Scalar,
                  indent = 2,
                  content = "age",
                },
                value = {
                  type = yaml.DocumentNode.Scalar,
                  indent = 2,
                  content = "12",
                },
              },
            },
          },
        },
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "vice president",
          },
          value = {
            type = yaml.DocumentNode.Mapping,
            indent = 2,
            content = {
              {
                type = yaml.DocumentNode.MappingEntry,
                indent = 2,
                key = {
                  type = yaml.DocumentNode.Scalar,
                  indent = 2,
                  content = "name",
                },
                value = {
                  type = yaml.DocumentNode.Scalar,
                  indent = 2,
                  content = "Lesser Wallaman",
                },
              },
              {
                type = yaml.DocumentNode.MappingEntry,
                indent = 2,
                key = {
                  type = yaml.DocumentNode.Scalar,
                  indent = 2,
                  content = "age",
                },
                value = {
                  type = yaml.DocumentNode.Scalar,
                  indent = 2,
                  content = "14",
                },
              },
            },
          },
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_mapping_in_sequence_document(testrun)
  local source = [[
- name: Chrys
  voice: high
- name: Sonner
  voice: deep]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Sequence,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.Mapping,
          indent = 2,
          content = {
            {
              type = yaml.DocumentNode.MappingEntry,
              indent = 2,
              key = {
                type = yaml.DocumentNode.Scalar,
                indent = 2,
                content = "name",
              },
              value = {
                type = yaml.DocumentNode.Scalar,
                indent = 2,
                content = "Chrys",
              },
            },
            {
              type = yaml.DocumentNode.MappingEntry,
              indent = 2,
              key = {
                type = yaml.DocumentNode.Scalar,
                indent = 2,
                content = "voice",
              },
              value = {
                type = yaml.DocumentNode.Scalar,
                indent = 2,
                content = "high",
              },
            },
          },
        },
        {
          type = yaml.DocumentNode.Mapping,
          indent = 2,
          content = {
            {
              type = yaml.DocumentNode.MappingEntry,
              indent = 2,
              key = {
                type = yaml.DocumentNode.Scalar,
                indent = 2,
                content = "name",
              },
              value = {
                type = yaml.DocumentNode.Scalar,
                indent = 2,
                content = "Sonner",
              },
            },
            {
              type = yaml.DocumentNode.MappingEntry,
              indent = 2,
              key = {
                type = yaml.DocumentNode.Scalar,
                indent = 2,
                content = "voice",
              },
              value = {
                type = yaml.DocumentNode.Scalar,
                indent = 2,
                content = "deep",
              },
            },
          },
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_anchor_document(testrun)
  local source = [[
- &name chrys
- *name]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Sequence,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.Scalar,
          indent = 2,
          content = "chrys",
        },
        {
          type = yaml.DocumentNode.Scalar,
          indent = 2,
          content = "chrys",
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_bad_anchor_document(testrun)
  local source = "- *unknown"
  local _, err = generate_document_2(source)
  if err and err:find("Undefined anchor: unknown") then
    return report_pass(testrun)
  elseif err then
    return report_fail(testrun, string.format("Error message has been changed: \"%s\"", err))
  else
    return report_fail(testrun, "Parser did not yield an error")
  end
end

function M.test_escaped_scalar_document(testrun)
  local source = [[name: "very\tdifficult\tto\tpronounce"]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Mapping,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "name",
          },
          value = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "very\tdifficult\tto\tpronounce",
          },
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_unescaped_scalar_document(testrun)
  local source = [[saying: 'It''s not hard']]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Mapping,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "saying",
          },
          value = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "It's not hard",
          },
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_flow_sequence_document(testrun)
  local source = "list: [item 1, item 2, item 3]"
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Mapping,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "list",
          },
          value = {
            type = yaml.DocumentNode.Sequence,
            indent = 0,
            content = {
              {
                type = yaml.DocumentNode.Scalar,
                content = "item 1",
              },
              {
                type = yaml.DocumentNode.Scalar,
                content = "item 2",
              },
              {
                type = yaml.DocumentNode.Scalar,
                content = "item 3",
              },
            },
          },
        },
      },
    },
  }
  local document = generate_document_2(source)
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_flow_mapping_document(testrun)
  local source = "stuff: {key 1: value 1, key 2: value 2}"
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Mapping,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "stuff",
          },
          value = {
            type = yaml.DocumentNode.Mapping,
            indent = 0,
            content = {
              {
                type = yaml.DocumentNode.MappingEntry,
                key = {
                  type = yaml.DocumentNode.Scalar,
                  content = "key 1",
                },
                value = {
                  type = yaml.DocumentNode.Scalar,
                  content = "value 1",
                },
              },
              {
                type = yaml.DocumentNode.MappingEntry,
                key = {
                  type = yaml.DocumentNode.Scalar,
                  content = "key 2",
                },
                value = {
                  type = yaml.DocumentNode.Scalar,
                  content = "value 2",
                },
              },
            },
          },
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_nested_flow_document(testrun)
  local source = "more stuff: {intro: [no, {one: 1}, [knows], {}, [], ], outro: {count: 2, phenome: try}}"
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Mapping,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.MappingEntry,
          indent = 0,
          key = {
            type = yaml.DocumentNode.Scalar,
            indent = 0,
            content = "more stuff",
          },
          value = {
            type = yaml.DocumentNode.Mapping,
            indent = 0,
            content = {
              {
                type = yaml.DocumentNode.MappingEntry,
                key = {
                  type = yaml.DocumentNode.Scalar,
                  content = "intro",
                },
                value = {
                  type = yaml.DocumentNode.Sequence,
                  content = {
                    {
                      type = yaml.DocumentNode.Scalar,
                      content = "no",
                    },
                    {
                      type = yaml.DocumentNode.Mapping,
                      content = {
                        {
                          type = yaml.DocumentNode.MappingEntry,
                          key = {
                            type = yaml.DocumentNode.Scalar,
                            content = "one",
                          },
                          value = {
                            type = yaml.DocumentNode.Scalar,
                            content = "1",
                          },
                        },
                      },
                    },
                    {
                      type = yaml.DocumentNode.Sequence,
                      content = {
                        {
                          type = yaml.DocumentNode.Scalar,
                          content = "knows"
                        },
                      },
                    },
                    {
                      type = yaml.DocumentNode.Mapping,
                      content = {},
                    },
                    {
                      type = yaml.DocumentNode.Sequence,
                      content = {},
                    },
                  },
                },
              },
              {
                type = yaml.DocumentNode.MappingEntry,
                key = {
                  type = yaml.DocumentNode.Scalar,
                  content = "outro",
                },
                value = {
                  type = yaml.DocumentNode.Mapping,
                  content = {
                    {
                      type = yaml.DocumentNode.MappingEntry,
                      key = {
                        type = yaml.DocumentNode.Scalar,
                        content = "count",
                      },
                      value = {
                        type = yaml.DocumentNode.Scalar,
                        content = "2",
                      },
                    },
                    {
                      type = yaml.DocumentNode.MappingEntry,
                      key = {
                        type = yaml.DocumentNode.Scalar,
                        content = "phenome",
                      },
                      value = {
                        type = yaml.DocumentNode.Scalar,
                        content = "try",
                      },
                    },
                  },
                },
              },
            },
          },
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_nested_sequence_document(testrun)
  local source = [[
- mapping:
    - item 1
    - item 2
- item 3]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Sequence,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.Mapping,
          indent = 2,
          content = {
            {
              type = yaml.DocumentNode.MappingEntry,
              indent = 2,
              key = {
                type = yaml.DocumentNode.Scalar,
                indent = 2,
                content = "mapping",
              },
              value = {
                type = yaml.DocumentNode.Sequence,
                indent = 4,
                content = {
                  {
                    type = yaml.DocumentNode.Scalar,
                    indent = 6,
                    content = "item 1",
                  },
                  {
                    type = yaml.DocumentNode.Scalar,
                    indent = 6,
                    content = "item 2",
                  },
                },
              },
            },
          },
        },
        {
          type = yaml.DocumentNode.Scalar,
          indent = 2,
          content = "item 3",
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_flow_in_sequence_document(testrun)
  local source = [[
- [entry, entry]
- {key: value, key: value}]]
  local expected = {
    type = yaml.DocumentNode.Root,
    content = {
      type = yaml.DocumentNode.Sequence,
      indent = 0,
      content = {
        {
          type = yaml.DocumentNode.Sequence,
          indent = 2,
          content = {
            {
              type = yaml.DocumentNode.Scalar,
              content = "entry"
            },
            {
              type = yaml.DocumentNode.Scalar,
              content = "entry"
            },
          },
        },
        {
          type = yaml.DocumentNode.Mapping,
          indent = 2,
          content = {
            {
              type = yaml.DocumentNode.MappingEntry,
              key = {
                type = yaml.DocumentNode.Scalar,
                content = "key",
              },
              value = {
                type = yaml.DocumentNode.Scalar,
                content = "value"
              },
            },
            {
              type = yaml.DocumentNode.MappingEntry,
              key = {
                type = yaml.DocumentNode.Scalar,
                content = "key",
              },
              value = {
                type = yaml.DocumentNode.Scalar,
                content = "value"
              },
            },
          },
        },
      },
    },
  }
  local document, err = generate_document_2(source)
  if err then return report_fail(testrun, err) end
  local status, msg = check_document(expected, document)
  return test_result(testrun, status, msg)
end

function M.test_data_table(testrun)
  local test_vectors = {
    {
      file = "data_1.yaml",
      type = "file",
      expected = {
        name = "Example Wiki",
        author = "chrysplusplus",
        description = "This is an example wiki with a brief description, used to aid the development of cwiki.",
        features = {
          "autotitle",
          "autoauthor",
          "autodate",
        },
        vars = {
          disallowed = {
            "404",
            "cursewords",
          },
        },
        ["special-pages"] = {
          {
            path = "index",
            type = "index",
          },
          {
            path = "diary/diary",
            type = "virtual",
            generate = {
              use = "defaults/diary_index.yaml",
            },
          },
          {
            path = "tags",
            type = "virtual",
            generate = {
              use = "defaults/list_tags.yaml",
            },
          },
          {
            paths = {
              "404",
              "cursewords",
            },
            type = "disallow",
          },
        },
      },
    },
    {
      file = "data_2.md",
      type = "header",
      expected = {
        title = "Example Wiki Index Page",
        author = "chrysplusplus",
        date = "2026-11-09",
        features = {
          "autotitle",
          "autoauthor",
          "autodate",
        },
      },
    },
  }

  for i, t in ipairs(test_vectors) do
    if t.type == "file" then
      local data, err = yaml.load_file(DATA_FILES_DIR .. t.file)
      if err then return report_fail(testrun, string.format("On test %d: %s", i, err)) end
      local status, msg = check_data_table(t.expected, data)
      if status ~= "pass" then return report_fail(testrun, string.format("On test %d: %s", i, err)) end

    elseif t.type == "header" then
      local file, err, code = io.open(DATA_FILES_DIR .. t.file)
      if not file then report_fail(testrun, string.format("On test %d: Error opening file: %s (code %d)", i, err, code)) end
      local text = file:read "a"
      text = yaml.find_document_in_text(text)
      if #text == 0 then report_fail(testrun, string.format("On test %d: No document was found", i)) end
      local data, err = yaml.load_from_text(text)
      if err then report_fail(testrun, string.format("On test %d: %s", i, err)) end
      local status, msg = check_data_table(t.expected, data)
      if status ~= "pass" then return report_fail(testrun, string.format("On test %d: %s", i, msg)) end
    end
  end

  return report_pass(testrun)

end

return M
