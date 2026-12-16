-- nvim --clean --headless --cmd 'set rtp^=.' -l tests/trace_trail.lua
local api = vim.api
local trail = require 'trace_trail'
local function file(lines)
    local path = vim.fn.tempname()
    vim.fn.writefile(lines, path)
    return path
end
local main = file { 'call()', 'function work()', 'work()' }
local contract = file { 'type Runner interface {' }
vim.cmd.edit(main)
local function target(path, line)
    return { filename = path, lnum = line, col = 1, text = 'target' }
end
local function follow(method, key, items)
    vim.lsp.buf[method] = function(opts)
        opts.on_list { items = items }
    end
    trail.track(method, key)()
end
local function view()
    trail.open()
    return table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
end
local function press(key)
    vim.fn.maparg(key, 'n', false, true).callback()
end
trail.toggle()
follow('declaration', 'gD', { target(contract, 1) })
local choices = { target(main, 3), target(main, 2) }
vim.ui.select = function(_, _, cb)
    cb(nil)
end
follow('implementation', 'gi', choices)
assert(api.nvim_buf_get_name(0) == contract)
vim.ui.select = function(items, _, cb)
    cb(items[2])
end
follow('implementation', 'gi', choices)
assert(vim.fn.line '.' == 2)
local tree = view()
assert(tree:find 'Implementation trail  ·  2' and tree:find 'Interfaces  ·  1')
assert(tree:find '#03  gi' < tree:find '#02  gD')
api.nvim_win_set_cursor(0, { 2, 0 })
press '<CR>'
assert(vim.fn.line '.' == 1)
follow('definition', 'gd', { target(main, 2) })
tree = view()
assert(tree:find '├─ #03' and tree:find '└─ #04')
press 'q'
trail.toggle()
vim.lsp.buf.definition = function(opts)
    assert(opts == nil)
end
trail.track('definition', 'gd')()
trail.clear()
assert(view():find 'Implementation trail  ·  0')
press 'q'
vim.fn.delete(main)
vim.fn.delete(contract)
print 'Trace tests passed'
