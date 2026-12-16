-- Editing defaults.
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.numberwidth = 9
-- Absolute numbers on the left, relative distances on the right.
vim.opt.statuscolumn = "%s%C%{&nu && v:virtnum == 0 ? printf('%4d', v:lnum) : ''}" .. "%{&rnu && v:virtnum == 0 ? printf(' %3d ', v:relnum) : ' '}"
vim.opt.expandtab = true
vim.opt.tabstop = 4
vim.opt.softtabstop = 4
vim.opt.shiftwidth = 4
vim.opt.wrap = true
vim.opt.linebreak = true
vim.opt.breakindent = true
vim.opt.textwidth = 0
vim.opt.termguicolors = true
vim.opt.background = 'dark'
vim.opt.completeopt = { 'menu', 'menuone', 'noselect', 'popup' }
-- Keep Go's bundled filetype plugin from switching to literal tabs.
vim.g.go_recommended_style = false

-- Keep sections expanded until explicitly folded.
vim.opt.foldlevelstart = 99
vim.api.nvim_create_autocmd({ 'FileType', 'BufWinEnter', 'LspAttach' }, {
    callback = function(event)
        local buf = event.buf
        if vim.bo[buf].buftype ~= '' or vim.bo[buf].filetype == '' then return end
        local expr
        if next(vim.lsp.get_clients({ bufnr = buf, method = 'textDocument/foldingRange' })) then
            expr = 'v:lua.vim.lsp.foldexpr()'
        else
            local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype)
            if lang and vim.treesitter.language.add(lang) and vim.treesitter.query.get(lang, 'folds') then
                expr = 'v:lua.vim.treesitter.foldexpr()'
            end
        end
        for _, win in ipairs(vim.fn.win_findbuf(buf)) do
            local opts = vim.wo[win][0]
            if not opts.diff then
                if expr and opts.foldexpr ~= expr then opts.foldexpr = expr end
                local method = expr and 'expr' or 'indent'
                if opts.foldmethod ~= method then opts.foldmethod = method end
            end
        end
    end,
})
vim.keymap.set('n', '<Space>f', 'za', { desc = 'Toggle fold under cursor' })

-- Clear search highlighting with Escape.
vim.keymap.set('n', '<Esc>', '<Cmd>nohlsearch<CR>', { desc = 'Clear search highlighting' })

-- Toggle comments using Neovim's built-in commenting mappings.
-- Some terminals send Ctrl+/ as Ctrl+_.
for _, key in ipairs { '<C-/>', '<C-_>' } do
    vim.keymap.set('n', key, 'gcc', { remap = true, desc = 'Toggle line comment' })
    vim.keymap.set('x', key, 'gc', { remap = true, desc = 'Toggle selection comments' })
end

-- Render a snapshot in its own tab so the original splits and cursor stay intact.
vim.api.nvim_create_autocmd('FileType', {
    pattern = 'markdown',
    callback = function(event)
        local function toggle()
            if vim.b.markdown_preview then
                vim.cmd.close()
                return
            end

            local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
            local cursor = vim.api.nvim_win_get_cursor(0)
            vim.cmd.tabnew()
            vim.b.markdown_preview = true
            vim.bo.buftype = 'nofile'
            vim.bo.bufhidden = 'wipe'
            vim.bo.buflisted = false
            vim.bo.swapfile = false
            vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
            vim.bo.modifiable = false
            vim.wo.number = false
            vim.wo.relativenumber = false
            vim.wo.statuscolumn = ''
            vim.api.nvim_win_set_cursor(0, cursor)
            vim.bo.filetype = 'markdown'
            vim.keymap.set('n', 'q', toggle, { buffer = true, desc = 'Close Markdown preview' })
        end
        require('which-key').add { { '<Space>m', group = 'Markdown', buffer = event.buf } }
        vim.keymap.set('n', '<Space>mp', toggle, { buffer = event.buf, desc = 'Toggle Markdown preview' })
    end,
})

local trail = require('trace_trail')
vim.keymap.set('n', '<Space>tt', trail.toggle, { desc = 'Toggle LSP trace recording' })
vim.keymap.set('n', '<Space>tv', trail.open, { desc = 'View LSP trace tree' })
vim.keymap.set('n', '<Space>tc', trail.clear, { desc = 'Clear LSP trace' })

-- Bootstrap the plugin manager.
local lazypath = vim.fn.stdpath 'data' .. '/lazy/lazy.nvim'
if not vim.uv.fs_stat(lazypath) then
    local output = vim.fn.system {
        'git',
        'clone',
        '--filter=blob:none',
        '--branch=stable',
        'https://github.com/folke/lazy.nvim.git',
        lazypath,
    }
    if vim.v.shell_error ~= 0 then
        error('Could not install lazy.nvim:\n' .. output)
    end
end
vim.opt.rtp:prepend(lazypath)

require('lazy').setup({
    {
        'folke/which-key.nvim',
        event = 'VeryLazy',
        opts = {
            delay = 300,
            win = { border = 'rounded', padding = { 1, 2 } },
            layout = { spacing = 4 },
            icons = { mappings = false },
            triggers = {
                { '<Space>', mode = 'n' },
                { 'g', mode = 'n' },
            },
            spec = {
                { '<Space>', group = 'Shortcuts' },
                { '<Space>g', group = 'Git' },
                { '<Space>s', group = 'Search' },
                { '<Space>t', group = 'Trace Trail' },
                { 'g', group = 'Navigation and code' },
                { '<Space>?', function() require('which-key').show() end, desc = 'Browse keybindings' },
            },
        },
    },
    {
        'MeanderingProgrammer/render-markdown.nvim',
        ft = 'markdown',
        opts = {
            ignore = function(buf) return not vim.b[buf].markdown_preview end,
            anti_conceal = { enabled = false },
        },
    },
    {
        'nvim-telescope/telescope.nvim',
        dependencies = {
            'nvim-lua/plenary.nvim',
            { 'nvim-telescope/telescope-fzf-native.nvim', build = 'make' },
        },
        cmd = 'Telescope',
        keys = {
            { '<Space>sf', function() require('telescope.builtin').find_files() end, desc = 'Search files' },
            { '<Space>sg', function() require('telescope.builtin').live_grep() end, desc = 'Search project text' },
            { '<Space>sw', function() require('telescope.builtin').grep_string() end, desc = 'Search current word' },
            { '<Space><Space>', function() require('telescope.builtin').buffers() end, desc = 'Search open buffers' },
            { '<Space>s.', function() require('telescope.builtin').oldfiles() end, desc = 'Search recent files' },
            { '<Space>sh', function() require('telescope.builtin').help_tags() end, desc = 'Search help' },
            { '<Space>sk', function() require('telescope.builtin').keymaps() end, desc = 'Search keymaps' },
            { '<Space>ss', function() require('telescope.builtin').builtin() end, desc = 'Search Telescope pickers' },
            { '<Space>sd', function() require('telescope.builtin').diagnostics() end, desc = 'Search diagnostics' },
            { '<Space>sr', function() require('telescope.builtin').resume() end, desc = 'Resume last search' },
            {
                '<Space>/',
                function()
                    require('telescope.builtin').current_buffer_fuzzy_find(require('telescope.themes').get_dropdown {
                        winblend = 10,
                        previewer = false,
                    })
                end,
                desc = 'Fuzzy search current buffer',
            },
            {
                '<Space>s/',
                function()
                    require('telescope.builtin').live_grep {
                        grep_open_files = true,
                        prompt_title = 'Live Grep in Open Files',
                    }
                end,
                desc = 'Search text in open files',
            },
            {
                '<Space>sn',
                function() require('telescope.builtin').find_files { cwd = vim.fn.stdpath 'config' } end,
                desc = 'Search Neovim config files',
            },
            {
                '<Space>gs',
                function()
                    local actions = require 'telescope.actions'
                    require('telescope.builtin').git_status {
                        use_file_path = true,
                        expand_dir = true,
                        prompt_title = 'Uncommitted changes',
                        layout_strategy = 'horizontal',
                        layout_config = { width = 0.9, height = 0.85, preview_width = 0.6 },
                        attach_mappings = function(_, map)
                            map('i', '<Esc>', actions.close)
                            map('n', 'q', actions.close)
                            return true
                        end,
                    }
                end,
                desc = 'Browse uncommitted changes',
            },
            {
                '<Space>gh',
                function()
                    local actions = require 'telescope.actions'
                    require('telescope.builtin').git_bcommits {
                        use_file_path = true,
                        prompt_title = 'File history',
                        layout_strategy = 'horizontal',
                        layout_config = { width = 0.9, height = 0.85, preview_width = 0.6 },
                        attach_mappings = function(_, map)
                            actions.select_default:replace(actions.select_vertical)
                            map('i', '<Esc>', actions.close)
                            map('n', 'q', actions.close)
                            return true
                        end,
                    }
                end,
                desc = 'File Git history',
            },
        },
        opts = {
            defaults = {
                mappings = {
                    i = { ['<Esc>'] = 'close' },
                },
            },
        },
        config = function(_, opts)
            require('telescope').setup(opts)
            require('telescope').load_extension('fzf')
        end,
    },
    {
        'lewis6991/gitsigns.nvim',
        event = { 'BufReadPre', 'BufNewFile' },
        opts = { signcolumn = false },
        keys = {
            {
                '<Space>gd',
                function()
                    require('gitsigns').diffthis('HEAD', { unified = true })
                end,
                desc = 'Toggle inline diff against HEAD',
            },
            {
                '<Space>gb',
                function()
                    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
                        local buf = vim.api.nvim_win_get_buf(win)
                        if vim.bo[buf].filetype == 'gitsigns-blame' then
                            vim.api.nvim_win_close(win, true)
                            return
                        end
                    end
                    require('gitsigns').blame()
                end,
                desc = 'Toggle Git blame column',
            },
        },
    },
    {
        'nvim-neo-tree/neo-tree.nvim',
        branch = 'v3.x',
        cmd = 'Neotree',
        dependencies = { 'nvim-lua/plenary.nvim', 'MunifTanjim/nui.nvim' },
        keys = {
            { '<Space>e', '<Cmd>Neotree toggle float reveal<CR>', desc = 'Toggle floating file tree' },
        },
        opts = {
            sources = { 'filesystem' },
            enable_git_status = false,
            enable_diagnostics = false,
            window = {
                position = 'float',
                mappings = { ['<esc>'] = 'close_window' },
            },
        },
    },
    {
        'ellisonleao/gruvbox.nvim',
        priority = 1000,
        config = function()
            vim.cmd.colorscheme 'gruvbox'
        end,
    },
    {
        'saghen/blink.cmp',
        version = '1.*',
        opts = {
            keymap = {
                preset = 'super-tab',
                ['<C-y>'] = { 'select_and_accept', 'fallback' },
            },
            completion = {
                documentation = { auto_show = true, auto_show_delay_ms = 250 },
                trigger = { show_in_snippet = false },
            },
            sources = { default = { 'lsp', 'path', 'snippets', 'buffer' } },
            signature = { enabled = true },
            cmdline = { enabled = false },
        },
    },
    {
        'neovim/nvim-lspconfig',
        dependencies = {
            'saghen/blink.cmp',
            { 'mason-org/mason.nvim', opts = {} },
            'mason-org/mason-lspconfig.nvim',
        },
        config = function()
            vim.lsp.config('*', {
                capabilities = require('blink.cmp').get_lsp_capabilities(),
            })

            local servers = {
                'lua_ls',
                'ts_ls',
                'html',
                'cssls',
                'pyright',
                'gopls',
                'clangd',
                'csharp_ls',
            }

            vim.lsp.config('lua_ls', {
                settings = {
                    Lua = {
                        runtime = { version = 'LuaJIT' },
                        diagnostics = { globals = { 'vim' } },
                        workspace = {
                            checkThirdParty = false,
                            library = { vim.env.VIMRUNTIME },
                        },
                        telemetry = { enable = false },
                    },
                },
            })

            vim.api.nvim_create_autocmd('LspAttach', {
                group = vim.api.nvim_create_augroup('minimal-lsp', { clear = true }),
                callback = function(event)
                    local function map(keys, action, desc)
                        vim.keymap.set('n', keys, action, { buffer = event.buf, desc = desc })
                    end
                    map('gd', trail.track('definition', 'gd'), 'Go to definition')
                    map('gD', trail.track('declaration', 'gD'), 'Go to declaration')
                    map('gr', vim.lsp.buf.references, 'Find references')
                    map('gi', trail.track('implementation', 'gi'), 'Go to implementation')
                    map('K', vim.lsp.buf.hover, 'Hover documentation')
                    map('grn', vim.lsp.buf.rename, 'Rename symbol')
                    map('gra', vim.lsp.buf.code_action, 'Code action')
                end,
            })

            require('mason-lspconfig').setup {
                ensure_installed = servers,
                automatic_enable = servers,
            }
        end,
    },
}, {
    checker = { enabled = false },
    change_detection = { notify = false },
})
