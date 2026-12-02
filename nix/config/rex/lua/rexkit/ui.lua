-- Native prompts and session switching for the sessioniser.
local util = require("rexkit.util")

local M = {}

-- Call from an action, not from pcall: Rex pauses the action for the answer.
function M.pick(opts)
	local choice, reason, detail = rex.ui.pick(opts)
	if choice == nil and reason ~= "cancelled" then
		error(opts.title .. ": " .. (detail or reason or "no answer"), 0)
	end
	return choice
end

function M.picked_session(session_id, label, switched)
	if not switched then
		error(("Session %q is open. Select it with Change Session (Ctrl+A, S)."):format(label), 0)
	end
	return { session_id = session_id, label = label, switched = true }
end

function M.app_clients(session_id)
	local out = {}
	for _, c in ipairs(util.call("client.list", {}).clients or {}) do
		-- An app, or a client that didn't name its kind but shows sessions (a
		-- third-party app may not report one). CLI clients and agents can
		-- attach to sessions without displaying them.
		local kind = c.info and c.info.kind
		local shows = c.session_ids and #c.session_ids > 0
		local is_app = kind == "app" or ((kind == nil or kind == "other") and shows)
		if is_app and c.connection_state == "connected" then
			local has = session_id == nil
			for _, sid in ipairs(c.session_ids or {}) do
				if sid == session_id then has = true end
			end
			if has then table.insert(out, c) end
		end
	end
	return out
end

-- Shows `session_id` in the apps that are showing `from` (every app if nil).
-- Returns how many apps switched. A client can refuse: Rex Linux does unless
-- its Remote control setting is on for this host.
function M.select(session_id, from)
	local clients = M.app_clients(from)
	if #clients == 0 then clients = M.app_clients(nil) end
	local switched = 0
	for _, c in ipairs(clients) do
		local ok = pcall(util.call, "client.perform", {
			client_id = c.client_id,
			action = "session.select",
			args = { session_id = session_id },
		})
		if ok then switched = switched + 1 end
	end
	return switched
end

return M
