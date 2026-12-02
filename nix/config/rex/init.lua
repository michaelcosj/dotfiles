-- Ctrl+A prefix (Herdr uses the same map).
rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })
rex.bind("ctrl+a>r", "client.config.reload")
rex.bind("ctrl+a>shift+r", "client.config.reload")
rex.bind("ctrl+a>c", "client.tab.new")
-- : is Shift+; on a US keyboard, like tmux's command prompt.
rex.bind("ctrl+a>shift+;", "client.palette.toggle")

-- | is Shift+Backslash on a US keyboard; Rex matches unshifted keys.
rex.bind("ctrl+a>shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+a>-", "pane.split", { direction = "down" })
rex.bind("ctrl+a>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+a>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+a>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+a>l", "pane.focus", { direction = "right" })
rex.bind("ctrl+a>shift+h", "pane.resize", { direction = "left" })
rex.bind("ctrl+a>shift+j", "pane.resize", { direction = "down" })
rex.bind("ctrl+a>shift+k", "pane.resize", { direction = "up" })
rex.bind("ctrl+a>shift+l", "pane.resize", { direction = "right" })
rex.bind("ctrl+a>z", "pane.zoom")
rex.bind("ctrl+a>m", "pane.minimize_floating")

-- Accept both Herdr's p/n and tmux's Ctrl+P/Ctrl+N.
rex.bind("ctrl+a>p", "client.tab.previous")
rex.bind("ctrl+a>n", "client.tab.next")
rex.bind("ctrl+a>ctrl+p", "client.tab.previous")
rex.bind("ctrl+a>ctrl+n", "client.tab.next")
rex.bind("ctrl+a>shift+,", "client.tab.move", { direction = "backward" })
rex.bind("ctrl+a>shift+.", "client.tab.move", { direction = "forward" })

-- Use Rex's session picker in place of the project sessionizer.
rex.bind("ctrl+a>s", "session.switch")
rex.bind("ctrl+a>shift+s", "session.switch")

-- Project sessioniser and native program resume.
local rex_dir = (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/rex"
package.path = rex_dir .. "/lua/?.lua;" .. package.path

require("rexkit.native_resume")

local projects = require("rexkit.projects")
local ui = require("rexkit.ui")

rex.action({
	name = "project_pick",
	title = "Open Project",
	description = "Pick a project to open as a session, or switch to its open session.",
	category = "Projects",
	run = function(ctx)
		local projects_list = projects.list()
		local items = {}
		for i, item in ipairs(projects_list) do
			items[i] = {
				id = tostring(i),
				title = item.name,
				subtitle = item.root or "Session",
				icon = item.root and "folder" or "terminal",
				detail = item.session and "Open" or nil,
			}
		end
		local choice = ui.pick({ title = "Open project", placeholder = "Filter projects and sessions", items = items })
		if not choice then return end
		local item = projects_list[tonumber(choice)]
		local sid, switched = projects.open_item(item, ctx.session_id)
		return ui.picked_session(sid, item.name, switched)
	end,
})

rex.action({
	name = "project_list",
	title = "List Projects",
	category = "Projects",
	run = function()
		return projects.lines()
	end,
})

rex.action({
	name = "project_open",
	title = "Open Project by Name",
	category = "Projects",
	args = { type = "object", properties = { name = { type = "string" } }, required = { "name" } },
	run = function(ctx, args)
		local sid, switched = projects.open(args.name, ctx.session_id)
		return { session_id = sid, label = args.name, switched = switched }
	end,
})

rex.action({
	name = "project_snippet",
	title = "Copy Session as Project",
	description = "This session's tabs as a projects.lua entry.",
	category = "Projects",
	run = function(ctx)
		assert(ctx.session_id, "project_snippet needs a session")
		return projects.snippet(ctx.session_id)
	end,
})

rex.bind("ctrl+a>f", "project_pick")

-- Worktree sessions (lua/rexkit/worktrees.lua, bin/agent-worktree): a git
-- worktree of this session's project, opened as session <project>:<name>.
local worktrees = require("rexkit.worktrees")

rex.action({
	name = "worktree_pick",
	title = "Open Worktree",
	description = "Pick or name a git worktree of this project and open it as its own session.",
	category = "Projects",
	keywords = "git worktree branch",
	run = function(ctx)
		assert(ctx.session_id, "worktree_pick needs a session")
		local project = worktrees.project_of(ctx.session_id)
		assert(project, "this session is not in a git repository")
		local choice = ui.pick({
			title = "Open worktree: " .. project.name,
			placeholder = "Filter worktrees or type a new name",
			confirm = "Create worktree",
			items = worktrees.picker_items(project),
			allow_other = true,
		})
		if not choice then return end
		local name = type(choice) == "table" and choice.text:match("^%s*(.-)%s*$") or choice
		if name == "" then return end
		local sid, switched, label = worktrees.open_project(project, ctx.session_id, name)
		return ui.picked_session(sid, label, switched)
	end,
})

rex.action({
	name = "worktree_new",
	title = "New Worktree Session",
	category = "Projects",
	args = { type = "object", properties = { name = { type = "string" }, base = { type = "string" } }, required = { "name" } },
	run = function(ctx, args)
		assert(ctx.session_id, "worktree_new needs a session")
		local sid, switched, label = worktrees.open(ctx.session_id, args.name, args.base)
		return { session_id = sid, label = label, switched = switched }
	end,
})

rex.action({
	name = "worktree_remove",
	title = "Remove This Worktree",
	description = "Remove this session's worktree and its branch, then close the session. Refuses uncommitted or unmerged work.",
	category = "Projects",
	keywords = "git worktree delete close",
	run = function(ctx)
		assert(ctx.session_id, "worktree_remove needs a session")
		return { removed = worktrees.remove(ctx.session_id, false) }
	end,
})

rex.bind("ctrl+a>w", "worktree_pick")

-- Floating and docking panes (lua/rexkit/dock.lua).
local dock = require("rexkit.dock")

rex.action({
	name = "pane_float_focused",
	title = "Float Pane",
	description = "Move the focused pane out of the layout into a floating pane.",
	category = "Panes",
	keywords = "float undock pop out",
	run = function(ctx)
		assert(ctx.session_id and ctx.block_id, "pane_float_focused needs a focused pane")
		return dock.float(ctx.session_id, ctx.block_id)
	end,
})

rex.action({
	name = "pane_dock_focused",
	title = "Dock Floating Pane",
	description = "Put the focused floating pane back in the layout, along the edge it is nearest.",
	category = "Panes",
	keywords = "dock tile unfloat",
	run = function(ctx)
		assert(ctx.session_id and ctx.block_id, "pane_dock_focused needs a focused pane")
		return dock.dock(ctx.session_id, ctx.block_id)
	end,
})

-- Used by Neovim's agent panel: puts a pane (tiled, floating or detached)
-- along one edge of a tab at its full height or width.
rex.action({
	name = "pane_dock_edge",
	title = "Dock Pane at Edge",
	category = "Panes",
	args = {
		block_id = "string",
		side = "string?",
		size = "number?",
		window_id = "string?",
		focus = "boolean?",
		session_id = "string?",
	},
	run = function(ctx, args)
		local session_id = args.session_id or ctx.session_id
		assert(session_id, "pane_dock_edge needs a session")
		return dock.edge(session_id, args.block_id, args)
	end,
})

rex.action({
	name = "pane_float_block",
	title = "Float Pane by ID",
	category = "Panes",
	args = { block_id = "string", bounds = "array?", session_id = "string?" },
	run = function(ctx, args)
		local session_id = args.session_id or ctx.session_id
		assert(session_id, "pane_float_block needs a session")
		return dock.float(session_id, args.block_id, args.bounds)
	end,
})

rex.bind("ctrl+a>shift+f", "pane_float_focused")
rex.bind("ctrl+a>shift+d", "pane_dock_focused")
