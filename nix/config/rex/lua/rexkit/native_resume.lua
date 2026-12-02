-- Load after the legacy restore watcher has been stopped on the server.
-- Default to a shell for programs not listed here.
rex.set("resume.defaults", false)

rex.set("resume.trust.pi", {
	command = { "pi", "--session", rex.match.uuid },
})

rex.set("resume.trust.claude", {
	command = { "claude", "--resume", rex.match.uuid },
	flags = {
		["--model"] = { "keep", values = 1 },
		["--effort"] = { "keep", values = 1 },
		["--continue"] = "drop",
		["-c"] = "drop",
	},
})

-- Resession restores buffers for the working directory. Start plain Neovim;
-- do not replay the --cmd arguments inserted by its Nix wrapper.
rex.set("resume.trust.nvim", {
	command = { "nvim" },
	flags = { ["--cmd"] = { "drop", values = 1 } },
	detect = true,
	run = { "nvim" },
})
