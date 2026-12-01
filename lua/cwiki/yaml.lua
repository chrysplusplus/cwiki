-- Lightweight YAML parser, or subset thereof
-- author: chrysplusplus

-- TODO:
-- - Add UTF-8 support

local M = {}

local util = require "cwiki.util"
local dassert = util.dassert
local enum = util.enum
local enum_to_string = util.enum_to_string

-- Table of recognised YAML indicators; anything commented out is recognised in
-- YAML but not by this parser
local INDICATORS = {
  EOF          = -1,
  EOL          = "\n",
  COMMENT      = "#",
  SINGLE_QUOTE = "'",
  DOUBLE_QUOTE = '"',
  -- LITERAL      = "|",
  FOLDED       = ">",
  -- CHOMP_STRIP  = "-",
  -- CHOMP_KEEP   = "+",
  SEQ          = "-",
  -- MAP_KEY      = "?",
  MAP_VALUE    = ":",
  SEQ_BEGIN    = "[",
  SEQ_END      = "]",
  MAP_BEGIN    = "{",
  MAP_END      = "}",
  COLLECT      = ",",
  ANCHOR       = "&",
  ALIAS        = "*",
}

-- Table of escape characters recognised by YAML; again, anything commented out
-- is not recognised by this parser
local ESCAPES = { -- to the country
  -- ["0"] = "",   -- null
  -- ["a"] = "",   -- bell
  -- ["b"] = "",   -- backspace
  ["t"] = "\t", -- tab
  ["n"] = "\n", -- linefeed
  -- ["v"] = "",   -- verticaltab
  -- ["f"] = "",   -- formfeed
  -- ["r"] = "",   -- carriagereturn
  -- ["e"] = "",   -- escape
  -- [" "] = "",   -- space
  ['"'] = "\"", -- doublequote
  -- ["/"] = "",   -- slash
  ["\\"]  = "\\", -- backslash
  -- ["N"] = "",   -- nextline
  -- ["_"] = "",   -- nonbreakingspace
  -- ["L"] = "",   -- lineseparator
  -- ["P"] = "",   -- paragraphseparator
  -- ["x"] = "",   -- unicode8  (may be implemented at some point)
  -- ["u"] = "",   -- unicode16
  -- ["U"] = "",   -- unicode32
}

local ESCAPE = "\\"

-- Return the character or INDICATORS.EOF at index
local function peek(s, i)
  local ch = s:sub(i, i)
  if #ch == 0 then
    return INDICATORS.EOF
  else
    return ch
  end
end

-- Return true if character is end-of-line or end-of-file
local function is_eof_or_eol(ch)
  return ch == INDICATORS.EOL or ch == INDICATORS.EOF
end

-- Advance index to the next non-empty line; return the rest of the current
-- line and the new index
local function consume_line(s, idx)
  local b, e = s:find("\n+.", idx)
  if not b then
    return #s + 1, s:sub(idx)
  else
    return e, s:sub(idx, b - 1)
  end
end

-- Advance the index past whitespace; return the new index
local function consume_whitespace(s, idx)
  local i, _ = s:find("[^ \t]", idx)
  return i or #s + 1
end

-- Advance the index past the indentation whitespace; return the new index
local function consume_indent(s, idx)
  local i, _ = s:find("[^ ]", idx)
  return i or #s + 1
end

-- Advance the index just past the next word-boundary; return the new index and
-- matched word
local function consume_word(s, idx)
  local b, e = s:find("[%w_]+", idx)
  if not b then
    return #s + 1, ""
  else
    return e + 1, s:sub(b, e)
  end
end

local ANCHOR_NAME_PATTERN = "^[%a_][%w_]*"

-- Match the anchor name at the received index in the received string; if a
-- match was found, return the index of the character past the match and the
-- match itself, otherwise return the received index and a nil value,
-- representing no match
local function consume_anchor_name(s, idx)
  local b, e = s:find(ANCHOR_NAME_PATTERN, idx)
  if not b then return idx, nil end
  return e + 1, s:sub(b, e)
end

-- Trim trailing spaces from string
local function trim_trailing(s)
  local i, _ = s:find("%s+$")
  if not i then return s end
  return s:sub(1, i - 1)
end

local TokenType = enum{
  "DocumentEnd",
  "SingleQuote",
  "DoubleQuote",
  "Folded",
  "MapValue",
  "SeqBegin",
  "SeqEnd",
  "MapBegin",
  "MapEnd",
  "Collect",
  "Anchor",
  "Alias",
  "Seq",
  "PlainScalar",
  "UnescapedScalar",
  "EscapedScalar",
  "AnchorName",
  "FoldIndent",
  "FoldLine",
  "FoldNewline",
  "FoldEnd",
}

local TokeniserState = enum{
  "Finished",
  "FindBlockIndent",
  "FindBlockTokenStart",
  "FindBlockUnescapedScalarEnd",
  "FindBlockEscapedScalarEnd",
  "FindBlockPlainScalarEnd",
  "FindBlockAnchorName",
  "EmitBlockSingleQuote",
  "EmitBlockDoubleQuote",
  "FindFlowTokenStart",
  "FindFlowUnescapedScalarEnd",
  "FindFlowEscapedScalarEnd",
  "FindFlowPlainScalarEnd",
  "FindFlowAnchorName",
  "EmitFlowSingleQuote",
  "EmitFlowDoubleQuote",
  "FindFoldLineStart",
  "FindFoldLineEnd",
  "FindFoldIndent",
  "EmitFoldIndent",
  "EmitFoldEnd",
}

-- Tokeniser objects represent a generator that emits a sequence of lexical
-- tokens that represents the received source string
local Tokeniser = {}
function Tokeniser:new(s)
  local ret = {
    source = s,
    state = TokeniserState.FindBlockIndent,
    index = 1,
    line = { nr = 1, index = 0 },
    acc = { text = "", nr = 1, col = 1 },
    block_indent = 0,
    fold_indent = 0,
  }
  setmetatable(ret, {__index = self})
  return ret
end

-- Return the line, col position of the Tokeniser in the source
function Tokeniser:position()
  return self.line.nr, self.index - self.line.index
end

-- Return a table of { line = line, col = col }
function Tokeniser:position_table(t)
  local t = t or {}
  t.line, t.col = self:position()
  return t
end

-- Signal new line
function Tokeniser:newline()
  self.line.nr = self.line.nr + 1
  self.line.index = self.index - 1
end

-- Return the line, col of the save accumulator position
function Tokeniser:accumulator_position()
  return self.acc.nr, self.acc.col
end

-- Initialise accumulator to received value
function Tokeniser:set_accumulator(value)
  self.acc.nr, self.acc.col = self:position()
  self.acc.text = value
end

-- Return a table representing the token stored in the accumulator, optionally
-- using a transform function on the text
function Tokeniser:use_accumulator(transform)
  local transform = transform or function (...) return ... end
  local line, col = self:accumulator_position()
  return { text = transform(self.acc.text), line = line, col = col }
end

-- Return a new token of type `type` with optional values
--
-- Note: the text key of the returned table is defaulted to an empty string if
-- not provided
function Tokeniser:emit_token(type_, vars)
  if SINGLE_TEST and not type_ then print(debug.traceback("", 2)) end
  dassert(type_, "Not a member of TokenType")
  local token = vars or {}
  token.type = type_
  token.text = token.text or ""
  token.indent = token.indent or self.block_indent
  return token
end

local SIMPLE_TOKEN_MAP = {
  [INDICATORS.SINGLE_QUOTE] = TokenType.SingleQuote,
  [INDICATORS.DOUBLE_QUOTE] = TokenType.DoubleQuote,
  [INDICATORS.FOLDED]       = TokenType.Folded,
  [INDICATORS.SEQ]          = TokenType.Seq,
  [INDICATORS.MAP_VALUE]    = TokenType.MapValue,
  [INDICATORS.SEQ_BEGIN]    = TokenType.SeqBegin,
  [INDICATORS.SEQ_END]      = TokenType.SeqEnd,
  [INDICATORS.MAP_BEGIN]    = TokenType.MapBegin,
  [INDICATORS.MAP_END]      = TokenType.MapEnd,
  [INDICATORS.COLLECT]      = TokenType.Collect,
  [INDICATORS.ANCHOR]       = TokenType.Anchor,
  [INDICATORS.ALIAS]        = TokenType.Alias,
}

-- Return a token representing a special character with optional values
function Tokeniser:emit_character_token(ch, vars)
  local type_ = SIMPLE_TOKEN_MAP[ch]
  if DEBUG and not type_ then error(string.format("Unrecognised special character: '%s'", ch)) end
  local vars = vars or {}
  vars.text = ch
  return self:emit_token(type_, vars)
end

-- Return true if the tokeniser is finished, otherwise return false
function Tokeniser:is_finished()
  return self.state == TokeniserState.Finished
end

-- Set the tokeniser state to next_state
function Tokeniser:transition_state(next_state)
  if SINGLE_TEST and not next_state then print(debug.traceback("", 2)) end
  dassert(next_state, "Not a member of TokeniserState")
  self.state = next_state
end

-- Set the tokeniser to a block context
function Tokeniser:use_block_context()
  self.state = TokeniserState.FindBlockTokenStart
end

-- Set the tokeniser to a flow context
function Tokeniser:use_flow_context()
  self.state = TokeniserState.FindFlowTokenStart
end

-- Set the tokeniser to a folded context
function Tokeniser:use_folded_context()
  self.state = TokeniserState.FindFoldIndent
end

-- Advance the tokeniser state machine to emit the next token in the source, or
-- nil if the tokeniser is finished
function Tokeniser:next()
  if self.state == TokeniserState.Finished then
    return nil

  elseif self.state == TokeniserState.FindBlockIndent then
    local ch = peek(self.source, self.index)
    local new_index = consume_indent(self.source, self.index)
    local indent = new_index - self.index
    self.index = new_index
    self.block_indent = indent
    self:transition_state(TokeniserState.FindBlockTokenStart)
    return self:next()

  elseif self.state == TokeniserState.FindBlockTokenStart then
    local ch = peek(self.source, self.index)
    local lookahead = peek(self.source, self.index + 1)
    if ch == INDICATORS.EOF then
      self:transition_state(TokeniserState.Finished)
      return self:emit_token(TokenType.DocumentEnd)

    elseif ch == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self:transition_state(TokeniserState.FindBlockIndent)
      return self:next()

    elseif ch == INDICATORS.COMMENT then
      self.index = consume_line(self.source, self.index)
      self:newline()
      self:transition_state(TokeniserState.FindBlockIndent)
      return self:next()

    elseif ch == INDICATORS.SINGLE_QUOTE then
      self:transition_state(TokeniserState.FindBlockUnescapedScalarEnd)
      local token = self:emit_character_token(ch, self:position_table())
      self.index = self.index + 1
      self:set_accumulator("")
      return token

    elseif ch == INDICATORS.DOUBLE_QUOTE then
      self:transition_state(TokeniserState.FindBlockEscapedScalarEnd)
      local token = self:emit_character_token(ch, self:position_table())
      self.index = self.index + 1
      self:set_accumulator("")
      return token

    elseif ch == INDICATORS.SEQ and lookahead == " " then
      local token = self:emit_character_token(ch, self:position_table())
      self.index = self.index + 2
      return token

    elseif ch == INDICATORS.ANCHOR or ch == INDICATORS.ALIAS then
      self:transition_state(TokeniserState.FindBlockAnchorName)
      local token = self:emit_character_token(ch, self:position_table())
      self.index = self.index + 1
      return token

    elseif ch == INDICATORS.SEQ_BEGIN or ch == INDICATORS.MAP_BEGIN or ch == INDICATORS.FOLDED or ch == INDICATORS.MAP_VALUE or ch == INDICATORS.SEQ_END or ch == INDICATORS.MAP_END or ch == INDICATORS.COLLECT then
      local token = self:emit_character_token(ch, self:position_table())
      self.index = self.index + 1
      return token

    elseif ch == " " or ch == "\t" then
      self.index = self.index + 1
      return self:next()

    else
      self:set_accumulator(ch)
      self.index = self.index + 1
      self:transition_state(TokeniserState.FindBlockPlainScalarEnd)
      return self:next()
    end

  elseif self.state == TokeniserState.FindBlockPlainScalarEnd then
    local ch = peek(self.source, self.index)
    if ch == INDICATORS.EOF or ch == INDICATORS.EOL or ch == INDICATORS.COMMENT or ch == INDICATORS.DOUBLE_QUOTE or ch == INDICATORS.MAP_VALUE or ch == INDICATORS.SEQ_BEGIN or ch == INDICATORS.SEQ_END or ch == INDICATORS.MAP_BEGIN or ch == INDICATORS.MAP_END or ch == INDICATORS.ANCHOR or ch == INDICATORS.ALIAS then
      self:transition_state(TokeniserState.FindBlockTokenStart)
      return self:emit_token(TokenType.PlainScalar, self:use_accumulator(trim_trailing))

    else
      self.acc.text = self.acc.text .. ch
      self.index = self.index + 1
      return self:next()
    end

  elseif self.state == TokeniserState.FindBlockUnescapedScalarEnd then
    local ch = peek(self.source, self.index)
    local lookahead = peek(self.source, self.index + 1)
    if ch == INDICATORS.EOF then
      self:transition_state(TokeniserState.FindBlockTokenStart)
      return self:emit_token(TokenType.UnescapedScalar, self:use_accumulator())

    elseif ch == INDICATORS.EOL and lookahead == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self.index = self.index + 1
      self:newline()
      self.acc.text = self.acc.text .. "\n"
      return self:next()

    elseif ch == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self.acc.text = self.acc.text .. " "
      return self:next()

    elseif ch == INDICATORS.SINGLE_QUOTE and lookahead == INDICATORS.SINGLE_QUOTE then
      self.index = self.index + 2
      self.acc.text = self.acc.text .. "'"
      return self:next()

    elseif ch == INDICATORS.SINGLE_QUOTE then
      self:transition_state(TokeniserState.EmitBlockSingleQuote)
      return self:emit_token(TokenType.UnescapedScalar, self:use_accumulator())

    else
      self.acc.text = self.acc.text .. ch
      self.index = self.index + 1
      return self:next()
    end

  elseif self.state == TokeniserState.EmitBlockSingleQuote then
    local ch = peek(self.source, self.index)
    self:transition_state(TokeniserState.FindBlockTokenStart)
    local token = self:emit_character_token(INDICATORS.SINGLE_QUOTE, self:position_table())
    self.index = self.index + 1
    return token

  elseif self.state == TokeniserState.FindBlockEscapedScalarEnd then
    local ch = peek(self.source, self.index)
    local lookahead = peek(self.source, self.index + 1)
    if nil then
    elseif ch == INDICATORS.EOF then
      self:transition_state(TokeniserState.FindBlockTokenStart)
      return self:emit_token(TokenType.EscapedScalar, self:use_accumulator())

    elseif ch == INDICATORS.EOL and lookahead == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self.index = self.index + 1
      self:newline()
      self.acc.text = self.acc.text .. "\n"
      return self:next()

    elseif ch == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self.acc.text = self.acc.text .. " "
      return self:next()

    elseif ch == INDICATORS.DOUBLE_QUOTE then
      self:transition_state(TokeniserState.EmitBlockDoubleQuote)
      return self:emit_token(TokenType.EscapedScalar, self:use_accumulator())

    elseif ch == ESCAPE and lookahead == INDICATORS.EOF then
      error(string.format("Lone escape character at end-of-file: line %d, col %d", self:position()))

    elseif ch == ESCAPE then
      local escaped = ESCAPES[lookahead]
      if not escaped then error(string.format("Unrecognised escape character \\%s: line %d, col %d", lookahead, self:position())) end
      self.index = self.index + 2
      self.acc.text = self.acc.text .. escaped
      return self:next()

    else
      self.index = self.index + 1
      self.acc.text = self.acc.text .. ch
      return self:next()
    end

  elseif self.state == TokeniserState.EmitBlockDoubleQuote then
    local ch = peek(self.source, self.index)
    self:transition_state(TokeniserState.FindBlockTokenStart)
    local token = self:emit_character_token(INDICATORS.DOUBLE_QUOTE, self:position_table())
    self.index = self.index + 1
    return token

  elseif self.state == TokeniserState.FindBlockAnchorName then
    local ch = peek(self.source, self.index)
    local new_index, anchor_name = consume_anchor_name(self.source, self.index)
    self:transition_state(TokeniserState.FindBlockTokenStart)
    if not anchor_name then return self:next() end
    local token = self:emit_token(TokenType.AnchorName, self:position_table{ text = anchor_name })
    self.index = new_index
    return token

  elseif self.state == TokeniserState.FindFlowTokenStart then
    local ch = peek(self.source, self.index)
    if ch == INDICATORS.EOF then
      self:transition_state(TokeniserState.Finished)
      return self:emit_token(TokenType.DocumentEnd)

    elseif ch == " " or ch == "\t" then
      self.index = self.index + 1
      return self:next()

    elseif ch == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      return self:next()

    elseif ch == INDICATORS.COMMENT then
      self.index = consume_line(self.source, self.index)
      self:newline()
      return self:next()

    elseif ch == INDICATORS.SINGLE_QUOTE then
      self:transition_state(TokeniserState.FindFlowUnescapedScalarEnd)
      local token = self:emit_character_token(ch, self:position_table())
      self.index = self.index + 1
      self:set_accumulator("")
      return token

    elseif ch == INDICATORS.DOUBLE_QUOTE then
      self:transition_state(TokeniserState.FindFlowEscapedScalarEnd)
      local token = self:emit_character_token(ch, self:position_table())
      self.index = self.index + 1
      self:set_accumulator("")
      return token

    elseif ch == INDICATORS.FOLDED or ch == INDICATORS.SEQ or ch == INDICATORS.MAP_VALUE or ch == INDICATORS.SEQ_BEGIN or ch == INDICATORS.SEQ_END or ch == INDICATORS.MAP_BEGIN or ch == INDICATORS.MAP_END or ch == INDICATORS.COLLECT then
      local token = self:emit_character_token(ch, self:position_table())
      self.index = self.index + 1
      return token

    elseif ch == INDICATORS.ANCHOR or ch == INDICATORS.ALIAS then
      self:transition_state(TokeniserState.FindFlowAnchorName)
      local token = self:emit_character_token(ch, self:position_table())
      self.index = self.index + 1
      return token

    else
      self:set_accumulator(ch)
      self.index = self.index + 1
      self:transition_state(TokeniserState.FindFlowPlainScalarEnd)
      return self:next()
    end

  elseif self.state == TokeniserState.FindFlowPlainScalarEnd then
    local ch = peek(self.source, self.index)
    if ch == INDICATORS.EOF or ch == INDICATORS.EOL or ch == INDICATORS.COMMENT or ch == INDICATORS.DOUBLE_QUOTE or ch == INDICATORS.MAP_VALUE or ch == INDICATORS.SEQ_BEGIN or ch == INDICATORS.SEQ_END or ch == INDICATORS.MAP_BEGIN or ch == INDICATORS.MAP_END or ch == INDICATORS.COLLECT or ch == INDICATORS.ANCHOR or ch == INDICATORS.ALIAS then
      self:transition_state(TokeniserState.FindFlowTokenStart)
      return self:emit_token(TokenType.PlainScalar, self:use_accumulator(trim_trailing))

    else
      self.acc.text = self.acc.text .. ch
      self.index = self.index + 1
      return self:next()
    end

  elseif self.state == TokeniserState.FindFlowUnescapedScalarEnd then
    local ch = peek(self.source, self.index)
    local lookahead = peek(self.source, self.index + 1)
    if ch == INDICATORS.EOF then
      self:transition_state(TokeniserState.FindFlowTokenStart)
      return self:emit_token(TokenType.UnescapedScalar, self:use_accumulator())

    elseif ch == INDICATORS.EOL and lookahead == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self.index = self.index + 1
      self:newline()
      self.acc.text = self.acc.text .. "\n"
      return self:next()

    elseif ch == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self.acc.text = self.acc.text .. " "
      return self:next()

    elseif ch == INDICATORS.SINGLE_QUOTE and lookahead == INDICATORS.SINGLE_QUOTE then
      self.index = self.index + 2
      self.acc.text = self.acc.text .. "'"
      return self:next()

    elseif ch == INDICATORS.SINGLE_QUOTE then
      self:transition_state(TokeniserState.EmitFlowSingleQuote)
      return self:emit_token(TokenType.UnescapedScalar, self:use_accumulator())

    else
      self.acc.text = self.acc.text .. ch
      self.index = self.index + 1
      return self:next()
    end

  elseif self.state == TokeniserState.EmitFlowSingleQuote then
    local ch = peek(self.source, self.index)
    self:transition_state(TokeniserState.FindFlowTokenStart)
    local token = self:emit_character_token(INDICATORS.SINGLE_QUOTE, self:position_table())
    self.index = self.index + 1
    return token

  elseif self.state == TokeniserState.EmitFlowDoubleQuote then
    local ch = peek(self.source, self.index)
    self:transition_state(TokeniserState.FindFlowTokenStart)
    local token = self:emit_character_token(INDICATORS.DOUBLE_QUOTE, self:position_table())
    self.index = self.index + 1
    return token

  elseif self.state == TokeniserState.FindFlowEscapedScalarEnd then
    local ch = peek(self.source, self.index)
    local lookahead = peek(self.source, self.index + 1)
    if nil then
    elseif ch == INDICATORS.EOF then
      self:transition_state(TokeniserState.FindFlowTokenStart)
      return self:emit_token(TokenType.EscapedScalar, self:use_accumulator())

    elseif ch == INDICATORS.EOL and lookahead == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self.index = self.index + 1
      self:newline()
      self.acc.text = self.acc.text .. "\n"
      return self:next()

    elseif ch == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self.acc.text = self.acc.text .. " "
      return self:next()

    elseif ch == INDICATORS.DOUBLE_QUOTE then
      self:transition_state(TokeniserState.EmitFlowDoubleQuote)
      return self:emit_token(TokenType.EscapedScalar, self:use_accumulator())

    elseif ch == ESCAPE and lookahead == INDICATORS.EOF then
      error(string.format("Lone escape character at end-of-file: line %d, col %d", self:position()))

    elseif ch == ESCAPE then
      local escaped = ESCAPES[lookahead]
      if not escaped then local line, col = self:position(); error(string.format("Unrecognised escape character \\%s: line %d, col %d", lookahead, line, col)) end
      self.index = self.index + 2
      self.acc.text = self.acc.text .. escaped
      return self:next()

    else
      self.index = self.index + 1
      self.acc.text = self.acc.text .. ch
      return self:next()
    end

  elseif self.state == TokeniserState.FindFlowAnchorName then
    local ch = peek(self.source, self.index)
    local new_index, anchor_name = consume_anchor_name(self.source, self.index)
    self:transition_state(TokeniserState.FindFlowTokenStart)
    if not anchor_name then return self:next() end
    local token = self:emit_token(TokenType.AnchorName, self:position_table{ text = anchor_name })
    self.index = new_index
    return token

  elseif self.state == TokeniserState.FindFoldIndent then
    local new_index = consume_indent(self.source, self.index)
    if peek(self.source, new_index) == INDICATORS.EOL then
      self.index = new_index + 1
      return self:emit_token(TokenType.FoldNewline)
    end
    self.fold_indent = new_index - self.index
    self.index = new_index
    self:transition_state(TokeniserState.FindFoldLineStart)
    return self:emit_token(TokenType.FoldIndent, self:position_table{ indent = 0 })

  elseif self.state == TokeniserState.EmitFoldIndent then
    local new_index = consume_indent(self.source, self.index)
    local indent = new_index - self.index
    local relative_indent = indent - self.fold_indent
    if relative_indent < 0 and not is_eof_or_eol(peek(self.source, new_index)) then
      self.index = new_index
      self:transition_state(TokeniserState.EmitFoldEnd)
      return self:next()

    elseif relative_indent < 0 then
      self.index = new_index
      self:transition_state(TokeniserState.FindFoldLineStart)
      return self:next()
    end

    local token = self:emit_token(TokenType.FoldIndent, self:position_table{ indent = relative_indent })
    self.index = new_index
    self:transition_state(TokeniserState.FindFoldLineStart)
    return token

  elseif self.state == TokeniserState.FindFoldLineStart then
    local ch = peek(self.source, self.index)
    if ch == INDICATORS.EOF then
      self:transition_state(TokeniserState.EmitFoldEnd)
      return self:emit_token(TokenType.FoldNewline)

    elseif ch == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self:transition_state(TokeniserState.EmitFoldIndent)
      return self:emit_token(TokenType.FoldNewline)

    else
      self:set_accumulator(ch)
      self.index = self.index + 1
      self:transition_state(TokeniserState.FindFoldLineEnd)
      return self:next()
    end

  elseif self.state == TokeniserState.EmitFoldEnd then
    self:transition_state(TokeniserState.Finished)
    return self:emit_token(TokenType.FoldEnd)

  elseif self.state == TokeniserState.FindFoldLineEnd then
    local ch = peek(self.source, self.index)
    if ch == INDICATORS.EOF then
      self:transition_state(TokeniserState.EmitFoldEnd)
      return self:emit_token(TokenType.FoldLine, self:use_accumulator())

    elseif ch == INDICATORS.EOL then
      self.index = self.index + 1
      self:newline()
      self:transition_state(TokeniserState.EmitFoldIndent)
      return self:emit_token(TokenType.FoldLine, self:use_accumulator())

    else
      self.index = self.index + 1
      self.acc.text = self.acc.text .. ch
      return self:next()
    end
  end

  if DEBUG then error "Unreachable" end
end

-- Predicate for whether the token type is considered a scalar type
local function is_scalar_token(token)
  local ttype = dassert(token.type)
  return ttype == TokenType.PlainScalar or ttype == TokenType.UnescapedScalar or ttype == TokenType.EscapedScalar
end

-- Return a readable representation of the tokeniser state
local function print_tokeniser(t)
  return string.format(
    "{ source = \"...\", state = %s, index = %d, ... }",
    enum_to_string(TokeniserState, t.state),
    t.index)
end

-- Return a readable representation of a token
local function print_token(t)
  if not t then return nil end
  local keyvals = {}
  for k, v in pairs(t) do
    if k == "type" then
      table.insert(keyvals, string.format("type = %s", enum_to_string(TokenType, v)))
    elseif type(v) == "string" then
      table.insert(keyvals, string.format("%s = \"%s\"", k, v))
    elseif type(v) == "number" then
      table.insert(keyvals, string.format("%s = %d", k, v))
    elseif type(v) == "table" then
      table.insert(keyvals, string.format("%s = { ... }", k))
    end
  end

  return string.format("{ %s }", table.concat(keyvals, ", "))
end

-- Return a StackStream object wrapping a tokeniser
local function tokeniser_stream_adaptor(tokeniser)
  -- couldn't the tokeniser just be the upstream, since it has a :next method?
  local stream = require "cwiki.stream"
  local upstream = stream.Stream:new {
    next_fn = function (tknsr, ctrl)
      return ctrl, tknsr:next()
    end,
    invar = tokeniser,
    ctrl = 0,
  }
  return stream.StackStream:new(upstream)
end

local function source_from_token_stream(token_stream)
  return token_stream.upstream.invar
end

local DocumentNode = enum {
  "Root",
  "Scalar",
  "Sequence",
  "Mapping",
  "MappingEntry",
  "Anchor",
  "Alias",
}

-- Return a readable representation of a document tree
local function print_document_tree(tree)
  local visit_children, impl

  visit_children = function (lines, t, depth)
    local indent = string.rep(" ", depth)
    for _, node in ipairs(t.content) do
      table.insert(lines, indent .. "  {")
      for _, line in ipairs(impl(node, depth + 4)) do
        table.insert(lines, line)
      end
      table.insert(lines, indent .. "  }")
    end
  end

  impl = function (t, depth)
    if not t then return nil end
    local indent = string.rep(" ", depth)
    local lines = {}
    if t.type == DocumentNode.Root then
      table.insert(lines, "{")
      table.insert(lines, "  type = Root")
      table.insert(lines, "  content = {")
      for _, line in ipairs(impl(t.content, 4)) do
        table.insert(lines, line)
      end
      table.insert(lines, "  }")
      table.insert(lines, "}")
      return lines

    elseif t.type == DocumentNode.Scalar then
      table.insert(lines, indent .. "type = Scalar")
      table.insert(lines, indent .. string.format("content = '%s'", t.content))
      return lines

    elseif t.type == DocumentNode.Sequence then
      table.insert(lines, indent .. "type = Sequence")
      table.insert(lines, indent .. "content = {")
      for _, node in ipairs(t.content) do
        table.insert(lines, indent .. "  {")
        for _, line in ipairs(impl(node, depth + 4)) do
          table.insert(lines, line)
        end
        table.insert(lines, indent .. "  }")
      end
      table.insert(lines, indent .. "}")
      return lines

    elseif t.type == DocumentNode.Mapping then
      table.insert(lines, indent .. "type = Mapping")
      table.insert(lines, indent .. "content = {")
      for _, node in ipairs(t.content) do
        table.insert(lines, indent .. "  {")
        for _, line in ipairs(impl(node, depth + 4)) do
          table.insert(lines, line)
        end
        table.insert(lines, indent .. "  }")
      end
      table.insert(lines, indent .. "}")
      return lines

    elseif t.type == DocumentNode.MappingEntry then
      table.insert(lines, indent .. "type = MappingEntry")
      table.insert(lines, indent .. "key = {")
      for _, line in ipairs(impl(t.key, depth + 2)) do
        table.insert(lines, line)
      end
      table.insert(lines, indent .. "}")
      table.insert(lines, indent .. "value = {")
      for _, line in ipairs(impl(t.value, depth + 2)) do
        table.insert(lines, line)
      end
      table.insert(lines, indent .. "}")
      return lines
    end
  end

  return table.concat(impl(tree, 0), "\n")
end

local BlockSequenceParserState = enum {
  "Finished",
  "FindIndent",
  "FindChildIndent",
  "ExpectEntry",
  "PostEntry",
}

-- Parse a YAML block sequence node pattern at the head of the received token
-- stream; if there are no parsing errors then return the result, otherwise
-- return the erroneous token and a corresponding error message
--
-- Note that the received dispatch function is called on unrecognised tokens
local function parse_block_sequence(token_stream, dispatch_fn)
  local state = BlockSequenceParserState.FindIndent
  local token_stream = assert(token_stream)
  local dispatch_fn = dispatch_fn or function (...) return nil end

  local sequence_node = {
    type = DocumentNode.Sequence,
    content = {},
    indent = -1,
    child_indent = -1,
  }

  local parser
  parser = function ()
    if state == BlockSequenceParserState.Finished then return nil, "Parser finished" end

    local token = token_stream:next()
    if not token then
      state = BlockSequenceParserState.Finished
      return nil, "Nil token"
    end

    if state == BlockSequenceParserState.FindIndent and token.type == TokenType.Seq then
      sequence_node.indent = token.indent
      state = BlockSequenceParserState.FindChildIndent
      return parser()

    elseif state == BlockSequenceParserState.FindIndent then
      return token, "Unsupported token; you may be using the wrong parser type"

    elseif state == BlockSequenceParserState.FindChildIndent then
      if token.indent < sequence_node.indent then return token, "Sequence entries cannot be empty" end
      if token.indent == sequence_node.indent then
        sequence_node.child_indent = token.col - 1
      else
        sequence_node.child_indent = token.indent
      end
      token_stream:push(token)
      state = BlockSequenceParserState.ExpectEntry
      return parser()

    elseif state == BlockSequenceParserState.ExpectEntry and is_scalar_token(token) then
      local indent = (token.indent == sequence_node.indent) and (token.col - 1) or token.indent
      if indent ~= sequence_node.child_indent then return token, "Ambiguous indentation" end
      table.insert(sequence_node.content, {
        type = DocumentNode.Scalar,
        content = token.text,
        indent = indent,
        _token = token,
      })
      state = BlockSequenceParserState.PostEntry
      return parser()

    elseif state == BlockSequenceParserState.ExpectEntry and token.type == TokenType.DocumentEnd then
      token_stream:push(token)
      state = BlockSequenceParserState.Finished
      return sequence_node

    elseif state == BlockSequenceParserState.ExpectEntry then
      local node, err = dispatch_fn(token)
      if err then return node, err end
      if node.indent and node.indent ~= sequence_node.child_indent then node.indent = sequence_node.child_indent end
      table.insert(sequence_node.content, node)
      state = BlockSequenceParserState.PostEntry
      return parser()

    elseif state == BlockSequenceParserState.PostEntry and token.type == TokenType.DocumentEnd then
      token_stream:push(token)
      state = BlockSequenceParserState.Finished
      return sequence_node

    elseif state == BlockSequenceParserState.PostEntry and token.type == TokenType.Seq and token.indent > sequence_node.indent then
      return token, "Bad indentation in sequence"

    elseif state == BlockSequenceParserState.PostEntry and token.type == TokenType.Seq and token.indent == sequence_node.indent then
      state = BlockSequenceParserState.ExpectEntry
      return parser()

    elseif state == BlockSequenceParserState.PostEntry and token.type == TokenType.Seq then
      token_stream:push(token)
      state = BlockSequenceParserState.Finished
      return sequence_node

    elseif state == BlockSequenceParserState.PostEntry and token.type == TokenType.MapValue then
      local last_entry = table.remove(sequence_node.content)
      dassert(last_entry.type == DocumentNode.Scalar)
      local mapping_node, err = dispatch_fn(token, last_entry)
      if err then return mapping_node, err end
      table.insert(sequence_node.content, mapping_node)
      state = BlockSequenceParserState.PostEntry
      return parser()

    elseif state == BlockSequenceParserState.PostEntry and token.indent < sequence_node.indent then
      token_stream:push(token)
      state = BlockSequenceParserState.Finished
      return sequence_node

    elseif state == BlockSequenceParserState.PostEntry then
      return token, "Unexpected token in sequence"
    end

    if DEBUG then error "Unreachable" end
  end

  return parser()
end

local BlockMappingParserState = enum {
  "Finished",
  "ExpectMapValueToken",
  "ExpectMappingValue",
  "PostValue",
}

-- Parser a YAML block mapping node at the head of the received token stream
-- with the received initial token as the mapping key; if there are no parsing
-- errors, return the result, otherwise return the erroneous token and the
-- corresponding error message
--
-- Note that the received dispatch function is called on unrecognised tokens
local function parse_block_mapping(token_stream, initial_node, dispatch_fn)
  local state = BlockMappingParserState.ExpectMapValueToken
  local token_stream = assert(token_stream)
  local dispatch_fn = dispatch_fn or function (...) return nil end

  if initial_node.type ~= DocumentNode.Scalar then error "Initial mapping key must be a scalar" end

  local mapping_node = {
    type = DocumentNode.Mapping,
    content = {
      {
        type = DocumentNode.MappingEntry,
        key = initial_node,
        value = {},
        indent = initial_node.indent,
      },
    },
    indent = initial_node.indent,
  }

  local set_last_value
  set_last_value = function (val)
    local last_node = mapping_node.content[#mapping_node.content]
    val.indent = val.indent or last_node.key.indent
    last_node.value = val
  end

  local parser
  parser = function ()
    if state == BlockMappingParserState.Finished then return nil, "Parser finished" end

    local token = token_stream:next()
    if not token then
      state = BlockMappingParserState.Finished
      return nil, "Nil token"
    end

    if state == BlockMappingParserState.ExpectMapValueToken and token.type == TokenType.MapValue then
      state = BlockMappingParserState.ExpectMappingValue
      return parser()

    elseif state == BlockMappingParserState.ExpectMapValueToken then
      return token, string.format("Expected mapping indicator '%s'", INDICATORS.MAP_VALUE)

    elseif state == BlockMappingParserState.ExpectMappingValue and is_scalar_token(token) and token.indent > mapping_node.indent then
      set_last_value {
        type = DocumentNode.Scalar,
        content = token.text,
        indent = token.indent,
        _token = token,
      }
      state = BlockMappingParserState.PostValue
      return parser()

    elseif state == BlockMappingParserState.ExpectMappingValue and is_scalar_token(token) then
      set_last_value {
        type = DocumentNode.Scalar,
        content = token.text,
        _token = token,
      }
      state = BlockMappingParserState.PostValue
      return parser()

    elseif state == BlockMappingParserState.ExpectMappingValue and token.type == TokenType.MapValue then
      state = BlockMappingParserState.Finished
      return token, "Unexpected symbol after mapping indicator"

    elseif state == BlockMappingParserState.ExpectMappingValue and token.type == TokenType.DocumentEnd then
      token_stream:push(token)
      state = BlockMappingParserState.Finished
      return token, "Expected a value for mapping"

    elseif state == BlockMappingParserState.ExpectMappingValue then
      local token_or_node, err = dispatch_fn(token)
      if err then return token_or_node, err end
      set_last_value(token_or_node)
      state = BlockMappingParserState.PostValue
      return parser()

    elseif state == BlockMappingParserState.PostValue and token.type == TokenType.DocumentEnd then
      token_stream:push(token)
      state = BlockMappingParserState.Finished
      return mapping_node

    elseif state == BlockMappingParserState.PostValue and is_scalar_token(token) and token.indent == mapping_node.indent then
      table.insert(mapping_node.content, {
        type = DocumentNode.MappingEntry,
        key = {
          type = DocumentNode.Scalar,
          content = token.text,
          indent = token.indent,
        },
        value = {},
        indent = token.indent,
      })
      state = BlockMappingParserState.ExpectMapValueToken
      return parser()

    elseif state == BlockMappingParserState.PostValue and token.indent < mapping_node.indent then
      token_stream:push(token)
      state = BlockMappingParserState.Finished
      return mapping_node

    elseif state == BlockMappingParserState.PostValue and token.type == TokenType.MapValue then
      local last_value = mapping_node.content[#mapping_node.content].value
      if last_value.indent > mapping_node.indent and last_value.type == DocumentNode.Scalar then
        local nested_mapping_node, err = dispatch_fn(token, last_value)
        if err then return nested_mapping_node, err end
        set_last_value(nested_mapping_node)
        state = BlockMappingParserState.PostValue
        return parser()
      end

      return token, "Unexpected token after mapping value"

    elseif state == BlockMappingParserState.PostValue then
      return token, "Unexpected token after mapping value"
    end

    if DEBUG then error "Unreachable" end
  end

  return parser()
end

local AnchorParserState = enum {
  "Finished",
  "FindAnchorType",
  "ExpectAnchorName",
  "ExpectAliasName",
  "ExpectNode",
}

-- Create a function with the signature of a token parser that registers and
-- consumes YAML anchors and aliases; the return value will be a function that
-- behaves like any other token parser
local function create_anchor_parser()
  local known_anchors = {}
  local active_anchor

  local parser_anchor = function (token_stream, dispatch_fn)
    local state = AnchorParserState.FindAnchorType
    local token_stream = assert(token_stream)
    local dispatch_fn = dispatch_fn or function (...) return nil end

    local parser
    parser = function ()
      if state == AnchorParserState.Finished then return nil, "Parser finished" end

      local token = token_stream:next()
      if not token then return nil, "End of token stream" end

      if state == AnchorParserState.FindAnchorType and token.type == TokenType.Anchor then
        state = AnchorParserState.ExpectAnchorName
        return parser()

      elseif state == AnchorParserState.FindAnchorType and token.type == TokenType.Alias then
        state = AnchorParserState.ExpectAliasName
        return parser()

      elseif state == AnchorParserState then
        return token, "Expected anchor or alias indicator"

      elseif state == AnchorParserState.ExpectAnchorName and token.type == TokenType.AnchorName then
        active_anchor = token.text
        state = AnchorParserState.ExpectNode
        return parser()

      elseif state == AnchorParserState.ExpectAnchorName then
        return token, "Invalid anchor name"

      elseif state == AnchorParserState.ExpectAliasName and token.type == TokenType.AnchorName then
        local node = known_anchors[token.text]
        if not node then return token, string.format("Undefined anchor: %s", token.text) end
        state = AnchorParserState.Finished
        return node

      elseif state == AnchorParserState.ExpectAliasName then
        return token, "Invalid alias name"

      elseif state == AnchorParserState.ExpectNode then
        local node, err = dispatch_fn(token)
        if err then return node, err end
        known_anchors[active_anchor] = node
        state = AnchorParserState.Finished
        return node
      end

      if DEBUG then error "Unreachable" end
    end

    return parser()
  end

  return parser_anchor
end

local SandwichParserState = enum {
  "Finished",
  "ExpectStartIndicator",
  "ExpectFilling",
  "ExpectEndIndicator",
}

-- Parse a YAML scalar that is "sandwiched" between the received start and end
-- token types at the head of the received token stream; if there are no
-- parsing errors, return the result, otherwise return the erroneous token and
-- the corresponding error message
--
-- If the end token type and missing error message are not provided, then the
-- values for the start token type and missing error message are used instead
local function parse_sandwich(token_stream, start_token_type, start_missing_err, end_token_type, end_missing_err)
  local state = SandwichParserState.ExpectStartIndicator
  local token_stream = assert(token_stream)
  local start_token_type = assert(start_token_type)
  local end_token_type = end_token_type or start_token_type
  local start_missing_err = assert(start_missing_err)
  local end_missing_err = end_missing_err or start_missing_err
  local scalar

  local parser
  parser = function ()
    if state == SandwichParserState.Finished then return nil, "Parser finished" end

    local token = token_stream:next()
    if not token then return nil, "Token stream finished" end

    if state == SandwichParserState.ExpectStartIndicator and token.type == start_token_type then
      state = SandwichParserState.ExpectFilling
      return parser()

    elseif state == SandwichParserState.ExpectStartIndicator then
      return token, start_missing_err

    elseif state == SandwichParserState.ExpectFilling then
      scalar = {
        type = DocumentNode.Scalar,
        content = token.text,
        indent = token.indent,
        _token = token,
      }
      state = SandwichParserState.ExpectEndIndicator
      return parser()

    elseif state == SandwichParserState.ExpectEndIndicator and token.type == end_token_type then
      state = SandwichParserState.Finished
      return scalar

    elseif state == SandwichParserState.ExpectEndIndicator then
      return token, end_missing_err
    end
  end

  return parser()
end

local FoldedScalarParserState = enum {
  "Finished",
  "ExpectFoldedIndicator",
  "FindParagraphStart",
  "FoldParagraph",
  "JoinIndentedParagraph",
}

-- Parse a YAML folded scalar at the head of the received token stream; if
-- there are no parser errors, return the result, otherwise return the
-- erroneous token and the corresponding error message
local function parse_folded_scalar(token_stream)
  local state = FoldedScalarParserState.ExpectFoldedIndicator
  local token_stream = assert(token_stream)
  local tokeniser = source_from_token_stream(token_stream)

  local scalar_content = ""
  local scalar_indent = 0

  local parser
  parser = function ()
    if state == FoldedScalarParserState.Finished then return nil, "Parser finished" end

    local token = token_stream:next()
    if not token then return nil, "Token stream finished" end

    if state == FoldedScalarParserState.ExpectFoldedIndicator and token.type == TokenType.Folded then
      scalar_indent = token.indent
      state = FoldedScalarParserState.FindParagraphStart
      tokeniser:use_folded_context()
      return parser()

    elseif state == FoldedScalarParserState.ExpectFoldedIndicator then
      return token, "Expected folded indicator"

    elseif state == FoldedScalarParserState.FindParagraphStart and token.type == TokenType.FoldIndent and token.indent == 0 then
      if #scalar_content > 0 then scalar_content = scalar_content .. "\n" end
      return parser()

    elseif state == FoldedScalarParserState.FindParagraphStart and token.type == TokenType.FoldIndent and token.indent > 0 then
      if #scalar_content > 0 then scalar_content = scalar_content .. "\n\n" end
      scalar_content = scalar_content .. string.rep(" ", token.indent)
      state = FoldedScalarParserState.JoinIndentedParagraph
      return parser()

    elseif state == FoldedScalarParserState.FindParagraphStart and token.type == TokenType.FoldLine then
      if #scalar_content > 0 then scalar_content = scalar_content .. "\n" end
      scalar_content = scalar_content .. token.text
      state = FoldedScalarParserState.FoldParagraph
      return parser()

    elseif state == FoldedScalarParserState.FindParagraphStart and token.type == TokenType.FoldNewline then
      if #scalar_content > 0 then scalar_content = scalar_content .. "\n" end
      return parser()

    elseif state == FoldedScalarParserState.FindParagraphStart and token.type == TokenType.FoldEnd then
      state = FoldedScalarParserState.Finished
      tokeniser:use_block_context()
      return {
        type = DocumentNode.Scalar,
        content = scalar_content,
        indent = scalar_indent,
      }

    elseif state == FoldedScalarParserState.FoldParagraph and token.type == TokenType.FoldIndent then
      return parser()

    elseif state == FoldedScalarParserState.FoldParagraph and token.type == TokenType.FoldLine then
      scalar_content = scalar_content .. ' ' .. token.text
      return parser()

    elseif state == FoldedScalarParserState.FoldParagraph and token.type == TokenType.FoldNewline then
      state = FoldedScalarParserState.FindParagraphStart
      return parser()

    elseif state == FoldedScalarParserState.FoldParagraph and token.type == TokenType.FoldEnd then
      state = FoldedScalarParserState.Finished
      tokeniser:use_block_context()
      return {
        type = DocumentNode.Scalar,
        content = scalar_content,
        indent = scalar_indent,
      }

    elseif state == FoldedScalarParserState.JoinIndentedParagraph and token.type == TokenType.FoldIndent then
      scalar_content = scalar_content .. "\n" .. string.rep(" ", token.indent)
      return parser()

    elseif state == FoldedScalarParserState.JoinIndentedParagraph and token.type == TokenType.FoldLine then
      scalar_content = scalar_content .. token.text
      return parser()

    elseif state == FoldedScalarParserState.JoinIndentedParagraph and token.type == TokenType.FoldNewline then
      state = FoldedScalarParserState.FindParagraphStart
      return parser()

    elseif state == FoldedScalarParserState.JoinIndentedParagraph and token.type == TokenType.FoldEnd then
      state = FoldedScalarParserState.Finished
      tokeniser:use_block_context()
      return {
        type = DocumentNode.Scalar,
        content = scalar_content,
        indent = scalar_indent,
      }
    end

    if DEBUG then error "Unreachable" end
  end

  local ret = parser()
  return ret
end

local FlowSequenceParserState = enum {
  "Finished",
  "ExpectSeqBeginToken",
  "ExpectEntry",
  "PostEntry",
}

-- Parse a YAML flow sequence node at the head of the received token stream; if
-- there are no parser errors, return the result, otherwise return the
-- erroneous token and the corresponding error message
--
-- Note that the received dispatch function is called on unrecognised tokens
local function parse_flow_sequence(token_stream, dispatch_fn)
  local state = FlowSequenceParserState.ExpectSeqBeginToken
  local token_stream = assert(token_stream)
  local dispatch_fn = dispatch_fn or function (...) return nil end

  local tokeniser = source_from_token_stream(token_stream)

  local sequence_node = {
    type = DocumentNode.Sequence,
    indent = 0,
    content = {},
  }

  local parser
  parser = function ()
    if state == FlowSequenceParserState.Finished then return nil, "Parser finished" end

    local token = token_stream:next()
    if not token then return nil, "Token stream finished" end

    if state == FlowSequenceParserState.ExpectSeqBeginToken and token.type == TokenType.SeqBegin then
      state = FlowSequenceParserState.ExpectEntry
      sequence_node.indent = token.indent
      tokeniser:use_flow_context()
      return parser()

    elseif state == FlowSequenceParserState.ExpectSeqBeginToken then
      return token, "Expected start of flow sequence"

    elseif state == FlowSequenceParserState.ExpectEntry and token.type == TokenType.PlainScalar then
      table.insert(sequence_node.content, {
        type = DocumentNode.Scalar,
        content = token.text,
      })
      state = FlowSequenceParserState.PostEntry
      return parser()

    elseif state == FlowSequenceParserState.ExpectEntry and token.type == TokenType.Collect then
      return token, "Expected scalar in sequence"

    elseif state == FlowSequenceParserState.ExpectEntry and token.type == TokenType.SeqEnd then
      state = FlowSequenceParserState.Finished
      tokeniser:use_block_context()
      return sequence_node

    elseif state == FlowSequenceParserState.ExpectEntry then
      local node, err = dispatch_fn(token)
      if err then return node, err end
      table.insert(sequence_node.content, node)
      state = FlowSequenceParserState.PostEntry
      return parser()

    elseif state == FlowSequenceParserState.PostEntry and token.type == TokenType.Collect then
      state = FlowSequenceParserState.ExpectEntry
      return parser()

    elseif state == FlowSequenceParserState.PostEntry and token.type == TokenType.SeqEnd then
      state = FlowSequenceParserState.Finished
      tokeniser:use_block_context()
      return sequence_node

    elseif state == FlowSequenceParserState.PostEntry then
      return token, "Expected separator after entry"
    end

    if DEBUG then error "Unreachable" end
  end

  return parser()
end

local FlowMappingParserState = enum {
  "Finished",
  "ExpectMapBeginToken",
  "ExpectKey",
  "ExpectMapValueToken",
  "ExpectValue",
  "PostEntry",
}

-- Parse a YAML flow mapping node at the head of the received token stream; if
-- there are no parser errors, return the result, otherwise return the
-- erroneous token and the corresponding error message
--
-- Note that the received dispatch function is called on unrecognised tokens
local function parse_flow_mapping(token_stream, dispatch_fn)
  local state = FlowMappingParserState.ExpectMapBeginToken
  local token_stream = assert(token_stream)
  local dispatch_fn = dispatch_fn or function (...) return nil end

  local tokeniser = source_from_token_stream(token_stream)

  local mapping_node = {
    type = DocumentNode.Mapping,
    indent = 0,
    content = {},
  }

  local parser
  parser = function ()
    if state == FlowMappingParserState.Finished then return nil, "Parser finished" end

    local token = token_stream:next()
    if not token then return nil, "Token stream finished" end

    if state == FlowMappingParserState.ExpectMapBeginToken and token.type == TokenType.MapBegin then
      state = FlowMappingParserState.ExpectKey
      mapping_node.indent = token.indent
      tokeniser:use_flow_context()
      return parser()

    elseif state == FlowMappingParserState.ExpectMapBeginToken then
      return token, "Expected start of flow mapping"

    elseif state == FlowMappingParserState.ExpectKey and token.type == TokenType.PlainScalar then
      table.insert(mapping_node.content, {
        type = DocumentNode.MappingEntry,
        key = {
          type = DocumentNode.Scalar,
          content = token.text,
        },
        value = {},
      })
      state = FlowMappingParserState.ExpectMapValueToken
      return parser()

    elseif state == FlowMappingParserState.ExpectKey and (token.type == TokenType.SingleQuote or token.type == TokenType.DoubleQuote) then
      local scalar, err = dispatch_fn(token)
      if err then return scalar, err end
      table.insert(mapping_node.content, {
        type = DocumentNode.MappingEntry,
        key = scalar,
        value = {},
      })
      state = FlowMappingParserState.ExpectMapValueToken
      return parser()

    elseif state == FlowMappingParserState.ExpectKey and token.type == TokenType.MapEnd then
      state = FlowMappingParserState.Finished
      tokeniser:use_block_context()
      return mapping_node

    elseif state == FlowMappingParserState.ExpectKey then
      return token, "Expected key; only scalars can be used"

    elseif state == FlowMappingParserState.ExpectMapValueToken and token.type == TokenType.MapValue then
      state = FlowMappingParserState.ExpectValue
      return parser()

    elseif state == FlowMappingParserState.ExpectMapValueToken then
      return token, "Expected mapping indicator"

    elseif state == FlowMappingParserState.ExpectValue and token.type == TokenType.PlainScalar then
      mapping_node.content[#mapping_node.content].value = {
        type = DocumentNode.Scalar,
        content = token.text,
      }
      state = FlowMappingParserState.PostEntry
      return parser()

    elseif state == FlowMappingParserState.ExpectValue and (token.type == TokenType.MapEnd or token.type == TokenType.Collect) then
      return token, "Map values cannot be empty"

    elseif state == FlowMappingParserState.ExpectValue then
      local node, err = dispatch_fn(token)
      if err then return node, err end
      mapping_node.content[#mapping_node.content].value = node
      state = FlowMappingParserState.PostEntry
      return parser()

    elseif state == FlowMappingParserState.PostEntry and token.type == TokenType.Collect then
      state = FlowMappingParserState.ExpectKey
      return parser()

    elseif state == FlowMappingParserState.PostEntry and token.type == TokenType.MapEnd then
      state = FlowMappingParserState.Finished
      tokeniser:use_block_context()
      return mapping_node

    elseif state == FlowMappingParserState.PostEntry then
      return token, "Expected mapping entry separator"
    end

    if DEBUG then error "Unreachable" end
  end

  return parser()
end

-- Parse a YAML document at the head of the received token stream; if there are
-- no parsing errors, return the result, otherwise return the erroneous token
-- and the corresponding error message
local function parse_document(token_stream)
  local token_stream = assert(token_stream)
  local parser, parse_token

  local parse_anchor = create_anchor_parser()

  parse_token = function (token, accumulator)
    if token.type == TokenType.DocumentEnd then
      token_stream:push(token)
      return accumulator or {}

    elseif token.type == TokenType.Seq and not accumulator then
      token_stream:push(token)
      local token_or_doc, err = parse_block_sequence(token_stream, parse_token)
      if err then return token_or_doc, err end
      accumulator = token_or_doc
      return parser(accumulator)

    elseif is_scalar_token(token) and not accumulator then
      accumulator = {
        type = DocumentNode.Scalar,
        content = token.text,
        indent = token.indent,
        _token = token,
      }
      return parser(accumulator)

    elseif token.type == TokenType.MapValue and accumulator and accumulator.type == DocumentNode.Scalar then
      token_stream:push(token)
      local token_or_doc, err = parse_block_mapping(token_stream, accumulator, parse_token)
      if err then return token_or_doc, err end
      accumulator = token_or_doc
      return parser(accumulator)

    elseif token.type == TokenType.Anchor or token.type == TokenType.Alias then
      token_stream:push(token)
      local token_or_doc, err = parse_anchor(token_stream, parse_token)
      if err then return token_or_doc, err end
      accumulator = token_or_doc
      return parser(accumulator)

    elseif token.type == TokenType.DoubleQuote then
      token_stream:push(token)
      local token_or_doc, err = parse_sandwich(token_stream, TokenType.DoubleQuote, "Expected double quote")
      if err then return token_or_doc, err end
      accumulator = token_or_doc
      return parser(accumulator)

    elseif token.type == TokenType.SingleQuote then
      token_stream:push(token)
      local token_or_doc, err = parse_sandwich(token_stream, TokenType.SingleQuote, "Expected single quote")
      if err then return token_or_doc, err end
      accumulator = token_or_doc
      return parser(accumulator)

    elseif token.type == TokenType.Folded then
      token_stream:push(token)
      local token_or_doc, err = parse_folded_scalar(token_stream)
      if err then return token_or_doc, err end
      accumulator = token_or_doc
      return parser(accumulator)

    elseif token.type == TokenType.SeqBegin then
      token_stream:push(token)
      local token_or_doc, err = parse_flow_sequence(token_stream, parse_token)
      if err then return token_or_doc, err end
      accumulator = token_or_doc
      return parser(accumulator)

    elseif token.type == TokenType.MapBegin then
      token_stream:push(token)
      local token_or_doc, err = parse_flow_mapping(token_stream, parse_token)
      if err then return token_or_doc, err end
      accumulator = token_or_doc
      return parser(accumulator)

    else
      token_stream:push(token)
      return accumulator or {}
    end

    if DEBUG then error "Unreachable" end
  end

  parser = function (accumulator)
    local token = token_stream:next()
    if not token then
      return accumulator or {}
    end

    return parse_token(token, accumulator)
  end

  local token_or_document_node, err = parser()
  if err then
    return token_or_document_node, err
  else
    return {
      type = DocumentNode.Root,
      content = token_or_document_node,
    }
  end
end

-- Load a data table from a YAML document and return it
local function load_from_document(document)
  if document.type == DocumentNode.Root then
    return load_from_document(document.content)

  elseif document.type == DocumentNode.Scalar then
    return document.content

  elseif document.type == DocumentNode.Sequence then
    local node = {}
    for _, entry in ipairs(document.content) do
      table.insert(node, load_from_document(entry))
    end
    return node

  elseif document.type == DocumentNode.Mapping then
    local node = {}
    for _, entry in ipairs(document.content) do
      assert(entry.type == DocumentNode.MappingEntry)
      local key = load_from_document(entry.key)
      local value = load_from_document(entry.value)
      node[key] = value
    end
    return node

  elseif document.type == DocumentNode.MappingEntry then
    local key = load_from_document(document.key)
    local value = load_from_document(document.value)
    return { [key] = value }
  end

  if DEBUG then error "Unreachable" end
end

-- Attempt to find a substring of text that represents a YAML document; if one
-- cannot be found, return nil
local function find_document_in_text(text)
  local _, begin = text:find "---\n."
  local end_, _ = text:find ".\n%.%.%."
  if not begin or not end_ then return nil end
  return text:sub(begin, end_)
end

-- Parse a text string as a YAML document and, if it valid, load its data
-- table, otherwise return an error token and an error message
local function load_from_text(text)
  local tokeniser = Tokeniser:new(text)
  local status, document_or_pcall_err, parser_err = pcall(parse_document, tokeniser_stream_adaptor(tokeniser))
  if not status then
    local line, col = tokeniser:position()
    return nil, string.format("Error on line %d, col %d: %s", line, col, document_or_pcall_err)
  elseif parser_err then
    return document_or_pcall_err, parser_err
  end
  return load_from_document(document_or_pcall_err)
end

-- Load a data table from a YAML file and return it, or a parser error
local function load_file(filename)
  local file, err, code = io.open(filename, "r")
  if not file then return nil, string.format("Error opening file: %s (code %d)", err, code) end
  local text = file:read "a"
  file:close()
  return load_from_text(text)
end

if DEBUG then
  local _debug_restrict_accessor_tbl = {
    __index = function (t, k)
      dassert(type(t) == "table")
      return dassert(rawget(t, k), string.format("Missing key: %s", tostring(k)))
    end,
    __newindex = function (...) error("Operation not permitted") end
  }

  -- debug accessor for enums
  setmetatable(TokenType, _debug_restrict_accessor_tbl)
  setmetatable(DocumentNode, _debug_restrict_accessor_tbl)
  setmetatable(BlockSequenceParserState, _debug_restrict_accessor_tbl)
  setmetatable(AnchorParserState, _debug_restrict_accessor_tbl)
  setmetatable(SandwichParserState, _debug_restrict_accessor_tbl)
  setmetatable(FoldedScalarParserState, _debug_restrict_accessor_tbl)
  setmetatable(FlowSequenceParserState, _debug_restrict_accessor_tbl)
  setmetatable(FlowMappingParserState, _debug_restrict_accessor_tbl)
end

-- Module Exports
M.Tokeniser           = Tokeniser
M.TokenType           = TokenType
M.DocumentNode        = DocumentNode
M.BlockSequenceParser = BlockSequenceParser
M.Parser              = Parser

M.tokeniser_stream_adaptor = tokeniser_stream_adaptor

M.find_document_in_text = find_document_in_text
M.load_file             = load_file
M.load_from_document    = load_from_document
M.load_from_text        = load_from_text
M.parse_block_mapping   = parse_block_mapping
M.parse_block_sequence  = parse_block_sequence
M.parse_document        = parse_document

if DEBUG then
  M.TokeniserState = TokeniserState

  M.print_tokeniser     = print_tokeniser
  M.print_token         = print_token
  M.print_document_tree = print_document_tree
end

return M

