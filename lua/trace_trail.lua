local M = {}
local api = vim.api
local enabled, visits, current = false, {}, nil
local documents = {}

-- Share one symbol request per document revision, including pending requests.
local function document(buf)
    local tick = api.nvim_buf_get_changedtick(buf)
    local doc = documents[buf]
    if not doc or doc.tick ~= tick then
        doc = { tick = tick }
        documents[buf] = doc
    end
    if doc.requested then
        return doc
    end
    local client = vim.lsp.get_clients({ bufnr = buf, method = 'textDocument/documentSymbol' })[1]
    if not client then
        return doc
    end
    doc.requested = true
    client:request('textDocument/documentSymbol', { textDocument = { uri = vim.uri_from_bufnr(buf) } }, function(err, symbols)
        if not err then
            doc.symbols = symbols
        end
    end, buf)
    return doc
end

-- A server may attach after a jump loads a new file.
api.nvim_create_autocmd('LspAttach', {
    callback = function(event)
        if documents[event.buf] then
            document(event.buf)
        end
    end,
})

local function position()
    local buf = api.nvim_get_current_buf()
    local line, col = unpack(api.nvim_win_get_cursor(0))
    return {
        path = api.nvim_buf_get_name(buf),
        line = line,
        col = col,
        word = vim.fn.expand '<cword>',
        text = vim.trim(api.nvim_get_current_line()),
        doc = document(buf),
    }
end

-- Keep the enclosing interface even when the innermost symbol is a method.
local function describe(p)
    local best, span, interface = nil, math.huge, false
    local function scan(symbols)
        for _, s in ipairs(symbols or {}) do
            local r = s.range or s.location.range
            local first, last = r.start.line, r['end'].line
            if first < p.line and p.line <= last + 1 then
                if s.kind == vim.lsp.protocol.SymbolKind.Interface then
                    interface = true
                end
                if last - first <= span then
                    best, span = s, last - first
                end
                scan(s.children)
            end
        end
    end
    scan(p.doc.symbols)
    local name = best and best.name or p.word
    return name, interface or p.text:match '^type%s+[%w_]+%s+interface%f[%W]' ~= nil or p.text:match '^[%w%s]*interface%s+[%w_]' ~= nil, best
end

local function visit(p, parent, action, source)
    p.id, p.parent, p.action, p.source = #visits + 1, parent, action, source
    visits[p.id] = p
    current = p
    return p
end

-- Returning with Ctrl-O can put us back at an earlier call site in the same file.
local function origin(p)
    local _, _, scope = describe(p)
    local function matches(n)
        if not n or n.path ~= p.path then
            return false
        end
        local _, _, other = describe(n)
        return n.line == p.line or (scope and scope == other)
    end
    if matches(current) then
        return current
    end
    for i = #visits, 1, -1 do
        local n = visits[i]
        if matches(n.source) then
            return n.parent
        end
        if matches(n) then
            return n
        end
    end
    if not scope and current and current.path == p.path then
        return current
    end
    return visit(p, nil, 'root')
end

local function jump(path, line, col)
    local pos = { line = line - 1, character = col }
    return vim.lsp.util.show_document({
        uri = vim.uri_from_fname(path),
        range = { start = pos, ['end'] = pos },
    }, 'utf-8', { focus = true })
end

function M.track(method, key)
    return function()
        if not enabled then
            return vim.lsp.buf[method]()
        end
        local source, session = position(), visits
        local win = api.nvim_get_current_win()
        local function choose(item)
            if not item or win ~= api.nvim_get_current_win() or source.path ~= api.nvim_buf_get_name(0) then
                return
            end
            local path = item.filename or api.nvim_buf_get_name(item.bufnr)
            if jump(path, item.lnum, item.col - 1) and enabled and visits == session then
                visit(position(), origin(source), key, source)
            end
        end
        vim.lsp.buf[method] {
            on_list = function(list)
                if #list.items == 1 then
                    return choose(list.items[1])
                end
                vim.ui.select(list.items, {
                    prompt = 'Go to ' .. method,
                    format_item = function(item)
                        return ('%s:%d  %s'):format(
                            vim.fn.fnamemodify(item.filename or api.nvim_buf_get_name(item.bufnr), ':~:.'),
                            item.lnum,
                            vim.trim(item.text or '')
                        )
                    end,
                }, choose)
            end,
        }
    end
end

function M.toggle()
    enabled = not enabled
    vim.notify(enabled and 'Trace recording' or 'Trace paused')
end

function M.clear()
    visits, current, documents = {}, nil, {}
    vim.notify 'Trace cleared'
end

-- Rebuild on open so late symbol responses can move interfaces out of the tree.
function M.open()
    local roots, interfaces, children, nearest = {}, {}, {}, {}
    for _, n in ipairs(visits) do
        local _, interface = describe(n)
        local parent = nearest[n.parent]
        if interface then
            table.insert(interfaces, n)
            nearest[n] = parent
        else
            nearest[n], children[n] = n, {}
            table.insert(children[parent] or roots, n)
        end
    end

    local lines, rows, selected = {}, {}, 1
    local function header(label, count)
        table.insert(lines, ('  %s  ·  %d'):format(label, count))
    end
    local function render(nodes, prefix)
        for i, n in ipairs(nodes) do
            local last = i == #nodes
            local branch = prefix and prefix .. (last and '└─ ' or '├─ ') or ''
            local name = describe(n)
            local via = n.source and ('  ← #%d %s:%d'):format(n.parent.id, n.source.word, n.source.line) or ''
            local path = vim.fn.fnamemodify(n.path, ':~:.')
            table.insert(
                lines,
                ('%s%s#%02d  %s  %s  %s:%d:%d%s  │ %s'):format(
                    n == current and '▶ ' or '  ',
                    branch,
                    n.id,
                    n.action,
                    name,
                    path,
                    n.line,
                    n.col + 1,
                    via,
                    n.text
                )
            )
            rows[#lines] = n
            if n == current then
                selected = #lines
            end
            if children[n] then
                render(children[n], (prefix or '') .. (last and '   ' or '│  '))
            end
        end
    end
    header('Implementation trail', #visits - #interfaces)
    render(roots, '')
    table.insert(lines, '')
    header('Interfaces', #interfaces)
    render(interfaces)
    if #visits == 0 then
        table.insert(lines, '  Use Space tt to record jumps with gd, gD or gi.')
    end

    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    local win = api.nvim_open_win(buf, true, {
        relative = 'editor',
        style = 'minimal',
        border = 'rounded',
        width = math.floor(vim.o.columns * 0.9),
        height = math.min(#lines, math.floor(vim.o.lines * 0.8)),
        row = math.floor(vim.o.lines * 0.08),
        col = math.floor(vim.o.columns * 0.05),
        title = enabled and ' Trace • recording ' or ' Trace • paused ',
        footer = ' Enter jump   q close ',
        footer_pos = 'right',
    })
    vim.wo[win].wrap = false
    vim.wo[win].cursorline = true
    api.nvim_win_set_cursor(win, { selected, 0 })
    local function close()
        api.nvim_win_close(win, true)
    end
    for _, key in ipairs { 'q', '<Esc>', '<Space>tv' } do
        vim.keymap.set('n', key, close, { buffer = buf })
    end
    vim.keymap.set('n', '<CR>', function()
        local n = rows[api.nvim_win_get_cursor(win)[1]]
        if not n then
            return
        end
        close()
        if jump(n.path, n.line, n.col) then
            current = n
        end
    end, { buffer = buf })
end

return M
